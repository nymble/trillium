// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// The local voice: a small struck-bell voice played on this device from
// routed MIDI (InstrumentRouter, destination "This device"). It matches
// firmware Bell (mode 4): one note at a time, and a new note chokes the
// sounding one at once, so a strike is never late waiting for a fade.
//
// Additive synthesis of eight partials with bell-like ratios. Velocity sets
// level and brightness. A note-off damps the ring (the board's Bell sends a
// note-off after its note length), All Sound Off / All Notes Off choke it.
// Pitch bend ±2 semitones applies to the next note.
//
// Real-time rules: `render` never allocates and never waits for a lock.
// MIDI arrives from other threads through `handle`, into a fixed queue the
// render thread takes with `try`; if the queue is busy at that instant the
// messages wait for the next block (a few milliseconds). No Apple
// framework: tested on Linux too.

import Foundation

public final class BellVoice: @unchecked Sendable {
    /// Partial frequency ratios (hum, prime, tierce, quint, nominal, upper).
    static let ratios: [Float] = [0.5, 1.0, 1.183, 1.506, 2.0, 2.514, 2.662, 3.011]
    /// Partial levels at full brightness (their sum stays below 1).
    static let levels: [Float] = [0.30, 0.55, 0.35, 0.22, 0.45, 0.16, 0.11, 0.08].map { $0 / 2.5 }
    /// Ring time (seconds to −60 dB) of each partial at A4; lower notes ring longer.
    static let ringSeconds: [Float] = [4.0, 2.8, 2.2, 1.8, 1.4, 0.8, 0.6, 0.45]
    /// Ring time after a note-off, seconds to −60 dB.
    static let releaseSeconds: Float = 0.9
    /// Choke time when a new note takes over, seconds.
    static let chokeSeconds: Float = 0.004
    /// Attack ramp, seconds (avoids a click; well below one audio buffer).
    static let attackSeconds: Float = 0.0008
    static let queueCapacity = 256
    static let partials = 8

    /// One sounding (or choking) note: per-partial oscillator state in
    /// buffers allocated once, so starting a note never allocates.
    final class Slot {
        var active = false
        var note: UInt8 = 0
        let re = UnsafeMutablePointer<Float>.allocate(capacity: BellVoice.partials)
        let im = UnsafeMutablePointer<Float>.allocate(capacity: BellVoice.partials)
        let cosW = UnsafeMutablePointer<Float>.allocate(capacity: BellVoice.partials)
        let sinW = UnsafeMutablePointer<Float>.allocate(capacity: BellVoice.partials)
        let amp = UnsafeMutablePointer<Float>.allocate(capacity: BellVoice.partials)
        let decay = UnsafeMutablePointer<Float>.allocate(capacity: BellVoice.partials)
        var released = false
        var releaseDecay: Float = 1
        var choke: Float = 1
        var chokeStep: Float = 0
        var attack: Float = 0
        var attackStep: Float = 1
        var renormCountdown = 0

        init() {
            for p in [re, im, cosW, sinW, amp, decay] { p.initialize(repeating: 0, count: BellVoice.partials) }
        }

        deinit {
            for p in [re, im, cosW, sinW, amp, decay] { p.deallocate() }
        }
    }

    public let sampleRate: Float
    /// Output level, 0…1.
    public var gain: Float {
        get { lock.lock(); defer { lock.unlock() }; return pendingGain }
        set { lock.lock(); pendingGain = max(0, min(1, newValue)); lock.unlock() }
    }

    private let lock = NSLock()
    private var queue: [(UInt8, UInt8, UInt8)]
    private var queued = 0
    private var dropped = 0
    private var pendingGain: Float = 0.8
    // Render-thread state.
    private var taken: [(UInt8, UInt8, UInt8)]
    private var current = Slot()
    private var fading = Slot()
    private var bendSemitones: Float = 0
    private var renderGain: Float = 0.8
    private var notesPlayed = 0

    public init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate > 0 ? sampleRate : 48_000)
        queue = Array(repeating: (0, 0, 0), count: Self.queueCapacity)
        taken = Array(repeating: (0, 0, 0), count: Self.queueCapacity)
    }

    /// Queue one MIDI 1.0 channel voice message (any channel). Thread-safe.
    public func handle(_ bytes: [UInt8]) {
        guard bytes.count >= 2, bytes[0] >= 0x80, bytes[0] < 0xF0 else { return }
        lock.lock(); defer { lock.unlock() }
        guard queued < Self.queueCapacity else { dropped += 1; return }
        queue[queued] = (bytes[0], bytes[1] & 0x7F, bytes.count > 2 ? bytes[2] & 0x7F : 0)
        queued += 1
    }

    /// Messages refused because the queue was full (never expected in play).
    public var droppedMessages: Int { lock.lock(); defer { lock.unlock() }; return dropped }

    /// Note-ons the render thread has started (for tests and the UI).
    public var started: Int { notesPlayed }

    /// True while anything is audible.
    public var isSounding: Bool { current.active || fading.active }

    /// The note sounding now, if any.
    public var soundingNote: UInt8? { current.active && !current.released ? current.note : nil }

    /// Render `frames` mono samples into `out` (overwrites). Real-time safe.
    public func render(_ out: UnsafeMutablePointer<Float>, frames: Int) {
        var n = 0
        if lock.try() {
            n = queued
            for i in 0..<n { taken[i] = queue[i] }
            queued = 0
            renderGain = pendingGain
            lock.unlock()
        }
        for i in 0..<n { apply(taken[i]) }
        for f in 0..<frames {
            out[f] = (tick(current) + tick(fading)) * renderGain
        }
    }

    /// Render into a new array (tests and offline checks).
    public func render(frames: Int) -> [Float] {
        var buf = [Float](repeating: 0, count: frames)
        buf.withUnsafeMutableBufferPointer { render($0.baseAddress!, frames: frames) }
        return buf
    }

    // MARK: Render thread

    private func apply(_ m: (UInt8, UInt8, UInt8)) {
        let (status, d1, d2) = m
        switch status & 0xF0 {
        case 0x90 where d2 > 0:
            start(note: d1, velocity: d2)
        case 0x80, 0x90:
            if current.active, current.note == d1, !current.released {
                current.released = true
                current.releaseDecay = Self.factor(seconds: Self.releaseSeconds, rate: sampleRate)
            }
        case 0xB0 where d1 == 120 || d1 == 123:
            chokeCurrent()
        case 0xE0:
            let v = Int(d1) | Int(d2) << 7
            bendSemitones = Float(v - 8192) / 8192 * 2
        default:
            break
        }
    }

    /// The sounding note becomes the fading one (a few ms choke) and its
    /// slot is free for the next note. A note already fading is cut.
    private func chokeCurrent() {
        guard current.active else { return }
        let old = fading
        fading = current
        current = old
        current.active = false
        if fading.chokeStep == 0 { fading.chokeStep = 1 / max(1, Self.chokeSeconds * sampleRate) }
    }

    private func start(note: UInt8, velocity: UInt8) {
        chokeCurrent()
        let v = Float(velocity) / 127
        let level = powf(v, 1.6)
        // Harder strikes bring out the upper partials.
        let bright = 0.35 + 0.65 * v
        let hz = 440 * powf(2, (Float(note) - 69 + bendSemitones) / 12)
        let ringScale = max(0.35, min(2.5, powf(440 / hz, 0.4)))
        let s = current
        s.active = true
        s.released = false
        s.releaseDecay = 1
        s.choke = 1
        s.chokeStep = 0
        s.renormCountdown = 0
        s.note = note
        for p in 0..<Self.partials {
            let f = hz * Self.ratios[p]
            guard f < sampleRate * 0.45 else { s.amp[p] = 0; continue }
            let w = 2 * Float.pi * f / sampleRate
            s.cosW[p] = cosf(w)
            s.sinW[p] = sinf(w)
            s.re[p] = 1
            s.im[p] = 0
            s.amp[p] = Self.levels[p] * level * (p >= 2 ? powf(bright, Float(p - 1) * 0.5) : 1)
            s.decay[p] = Self.factor(seconds: Self.ringSeconds[p] * ringScale, rate: sampleRate)
        }
        s.attack = 0
        s.attackStep = 1 / max(1, Self.attackSeconds * sampleRate)
        notesPlayed += 1
    }

    /// Per-sample multiplier that falls by 60 dB over `seconds`.
    static func factor(seconds: Float, rate: Float) -> Float {
        powf(0.001, 1 / max(1, seconds * rate))
    }

    private func tick(_ s: Slot) -> Float {
        guard s.active else { return 0 }
        var y: Float = 0
        var loudest: Float = 0
        for p in 0..<Self.partials where s.amp[p] > 0 {
            let r = s.re[p] * s.cosW[p] - s.im[p] * s.sinW[p]
            let i = s.re[p] * s.sinW[p] + s.im[p] * s.cosW[p]
            s.re[p] = r
            s.im[p] = i
            y += i * s.amp[p]
            s.amp[p] *= s.released ? min(s.decay[p], s.releaseDecay) : s.decay[p]
            loudest = max(loudest, s.amp[p])
        }
        // Keep the rotating phasors on the unit circle.
        s.renormCountdown -= 1
        if s.renormCountdown <= 0 {
            s.renormCountdown = 256
            for p in 0..<Self.partials where s.amp[p] > 0 {
                let m = (s.re[p] * s.re[p] + s.im[p] * s.im[p]).squareRoot()
                if m > 0 { s.re[p] /= m; s.im[p] /= m }
            }
        }
        if s.attack < 1 { s.attack = min(1, s.attack + s.attackStep) }
        y *= s.attack
        if s.chokeStep > 0 {
            s.choke -= s.chokeStep
            if s.choke <= 0 { s.active = false; return 0 }
            y *= s.choke
        }
        if loudest < 1e-5 { s.active = false }
        return y
    }
}

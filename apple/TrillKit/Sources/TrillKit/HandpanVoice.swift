// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// The built-in handpan voice for the phone Handpan instrument: a small
// polyphonic modal resonator. Each strike excites five damped partials
// tuned like a handpan note field (fundamental, a slightly detuned twin
// that beats gently, the octave, the compound fifth and a short metallic
// strike partial), so tones ring warm and long and overlap freely.
//
// MIDI in (any channel): note-on strikes (a note-off is ignored: a struck
// field rings out on its own), CC74 sets brightness, CC72 sets ring time,
// CC120 / CC123 choke everything. Velocity sets level and brightness.
// Pitch bend (0xE0) bends every ringing note; `bend(note:semitones:)` bends
// only the ringing notes of one pitch, for per-field expression.
//
// Real-time rules as BellVoice: render never allocates and never waits for
// a lock; MIDI from other threads goes through a fixed queue the render
// thread takes with try. No Apple framework: tested on Linux too.

import Foundation

public final class HandpanVoice: @unchecked Sendable {
    /// Partial frequency ratios: fundamental, beating twin, octave, compound fifth, strike.
    static let ratios: [Float] = [1.0, 1.0029, 2.0, 2.997, 5.04]
    /// Partial levels at full velocity and middle brightness.
    static let levels: [Float] = [0.50, 0.16, 0.30, 0.13, 0.07]
    /// Ring time (seconds to −60 dB) of each partial at A3; lower notes ring longer.
    static let ringSeconds: [Float] = [4.8, 4.2, 2.6, 1.4, 0.22]
    static let partials = 5
    /// Notes that can ring at once; one more strike chokes the oldest.
    public static let polyphony = 10
    /// Slots, a few more than the polyphony so a choked note fades while the new one starts.
    static let slots = 16
    static let attackSeconds: Float = 0.0015
    static let chokeSeconds: Float = 0.006
    static let queueCapacity = 256

    final class Slot {
        var active = false
        var choking = false
        var note: UInt8 = 0
        var order = 0
        let re = UnsafeMutablePointer<Float>.allocate(capacity: HandpanVoice.partials)
        let im = UnsafeMutablePointer<Float>.allocate(capacity: HandpanVoice.partials)
        let cosW = UnsafeMutablePointer<Float>.allocate(capacity: HandpanVoice.partials)
        let sinW = UnsafeMutablePointer<Float>.allocate(capacity: HandpanVoice.partials)
        let amp = UnsafeMutablePointer<Float>.allocate(capacity: HandpanVoice.partials)
        let decay = UnsafeMutablePointer<Float>.allocate(capacity: HandpanVoice.partials)
        var attack: Float = 0
        var attackStep: Float = 1
        var choke: Float = 1
        var chokeStep: Float = 0
        var renormCountdown = 0
        /// Unbent fundamental, Hz.
        var baseHz: Float = 440
        /// Per-note bend, semitones (added to the channel bend).
        var bend: Float = 0

        init() {
            for p in [re, im, cosW, sinW, amp, decay] { p.initialize(repeating: 0, count: HandpanVoice.partials) }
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
    private var queue: [Command]
    private var queued = 0
    private var dropped = 0
    private var pendingGain: Float = 0.8
    // Render-thread state.
    private var taken: [Command]
    private let pool: [Slot]
    private var renderGain: Float = 0.8
    private var brightness: Float = 0.5
    private var sustain: Float = 0.5
    private var counter = 0
    private var notesPlayed = 0
    /// Channel pitch bend, semitones.
    private var channelBend: Float = 0

    /// One queued message: a MIDI channel message, or a per-note bend.
    struct Command {
        var status: UInt8
        var d1: UInt8
        var d2: UInt8
        var bend: Float = 0
        var perNote = false
    }

    /// Largest bend accepted, semitones.
    public static let maxBend: Float = 12

    public init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate > 0 ? sampleRate : 48_000)
        queue = Array(repeating: Command(status: 0, d1: 0, d2: 0), count: Self.queueCapacity)
        taken = Array(repeating: Command(status: 0, d1: 0, d2: 0), count: Self.queueCapacity)
        pool = (0..<Self.slots).map { _ in Slot() }
    }

    /// Queue one MIDI 1.0 channel voice message (any channel). Thread-safe.
    public func handle(_ bytes: [UInt8]) {
        guard bytes.count >= 2, bytes[0] >= 0x80, bytes[0] < 0xF0 else { return }
        lock.lock(); defer { lock.unlock() }
        guard queued < Self.queueCapacity else { dropped += 1; return }
        queue[queued] = Command(status: bytes[0], d1: bytes[1] & 0x7F, d2: bytes.count > 2 ? bytes[2] & 0x7F : 0)
        queued += 1
    }

    /// Strike a note now (same as a note-on). Thread-safe.
    public func strike(note: UInt8, velocity: UInt8) { handle([0x90, note & 0x7F, max(1, velocity & 0x7F)]) }

    /// Bend the ringing notes of one pitch by `semitones` (others unchanged).
    /// A new strike of that pitch starts unbent. Thread-safe.
    public func bend(note: UInt8, semitones: Double) {
        let b = Float(semitones.isFinite ? semitones : 0)
        lock.lock(); defer { lock.unlock() }
        guard queued < Self.queueCapacity else { dropped += 1; return }
        queue[queued] = Command(status: 0, d1: note & 0x7F, d2: 0,
                                bend: max(-Self.maxBend, min(Self.maxBend, b)), perNote: true)
        queued += 1
    }

    /// Choke everything (All Sound Off).
    public func silence() { handle([0xB0, 120, 0]) }

    public var droppedMessages: Int { lock.lock(); defer { lock.unlock() }; return dropped }

    /// Note-ons the render thread has started (render thread or tests).
    public var started: Int { notesPlayed }

    /// Notes ringing now, not counting ones being choked (render thread or tests).
    public var activeVoices: Int { pool.reduce(0) { $0 + ($1.active && !$1.choking ? 1 : 0) } }

    /// True while anything is audible (render thread or tests).
    public var isSounding: Bool { pool.contains { $0.active } }

    /// Render mono samples into out (overwrites). Real-time safe.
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
            var y: Float = 0
            for s in pool where s.active { y += tick(s) }
            out[f] = Self.softClip(y * 0.55 * renderGain)
        }
    }

    /// Render into a new array (tests and offline checks).
    public func render(frames: Int) -> [Float] {
        var buf = [Float](repeating: 0, count: frames)
        buf.withUnsafeMutableBufferPointer { render($0.baseAddress!, frames: frames) }
        return buf
    }

    /// Gentle saturation so many strikes at once never clip: linear near 0, ±1 at most.
    static func softClip(_ x: Float) -> Float {
        let c = max(-3, min(3, x))
        return c * (27 + c * c) / (27 + 9 * c * c)
    }

    // MARK: Render thread

    private func apply(_ m: Command) {
        if m.perNote {
            for s in pool where s.active && !s.choking && s.note == m.d1 {
                s.bend = m.bend
                retune(s)
            }
            return
        }
        let (status, d1, d2) = (m.status, m.d1, m.d2)
        switch status & 0xF0 {
        case 0x90 where d2 > 0:
            start(note: d1, velocity: d2)
        case 0xB0 where d1 == 120 || d1 == 123:
            for s in pool where s.active { choke(s) }
        case 0xB0 where d1 == 74:
            brightness = Float(d2) / 127
        case 0xB0 where d1 == 72:
            sustain = Float(d2) / 127
        case 0xE0:
            let v = Int(d1) | (Int(d2) << 7)
            channelBend = Float(v - 8192) / 8192 * 2
            for s in pool where s.active { retune(s) }
        default:
            break
        }
    }

    private func choke(_ s: Slot) {
        guard s.active, !s.choking else { return }
        s.choking = true
        s.chokeStep = 1 / max(1, Self.chokeSeconds * sampleRate)
    }

    private func start(note: UInt8, velocity: UInt8) {
        // A field struck again restarts: the ringing one is damped.
        for s in pool where s.active && !s.choking && s.note == note { choke(s) }
        // Keep to the polyphony: choke the oldest ringing notes.
        var ringing = pool.filter { $0.active && !$0.choking }
        while ringing.count >= Self.polyphony, let oldest = ringing.min(by: { $0.order < $1.order }) {
            choke(oldest)
            ringing.removeAll { $0 === oldest }
        }
        // A free slot, else the quietest choking one (hard steal, never expected).
        let s = pool.first { !$0.active }
            ?? pool.filter { $0.choking }.min { $0.choke < $1.choke }
            ?? pool.min { $0.order < $1.order }!
        let v = Float(velocity) / 127
        let level = powf(v, 1.4)
        let bright = (0.45 + 0.55 * v) * (0.35 + 1.3 * brightness)
        let ring = 0.55 + 0.9 * sustain
        let hz = 440 * powf(2, (Float(note) - 69) / 12)
        let ringScale = max(0.5, min(1.8, powf(220 / hz, 0.35))) * ring
        counter += 1
        s.active = true
        s.choking = false
        s.note = note
        s.order = counter
        s.baseHz = hz
        s.bend = 0
        s.choke = 1
        s.chokeStep = 0
        s.renormCountdown = 0
        for p in 0..<Self.partials {
            let f = hz * Self.ratios[p]
            guard f < sampleRate * 0.45 else { s.amp[p] = 0; continue }
            let w = 2 * Float.pi * f / sampleRate
            s.cosW[p] = cosf(w)
            s.sinW[p] = sinf(w)
            s.re[p] = 1
            s.im[p] = 0
            let shape: Float = p >= 2 ? min(1.6, bright * (p == 4 ? v : 1)) : 1
            s.amp[p] = Self.levels[p] * level * shape
            s.decay[p] = Self.factor(seconds: Self.ringSeconds[p] * ringScale, rate: sampleRate)
        }
        s.attack = 0
        s.attackStep = 1 / max(1, Self.attackSeconds * sampleRate)
        notesPlayed += 1
    }

    /// Set the partial rotation for the slot's current bend. Phase stays continuous.
    private func retune(_ s: Slot) {
        let semis = s.bend + channelBend
        let hz = semis == 0 ? s.baseHz : s.baseHz * powf(2, semis / 12)
        for p in 0..<Self.partials where s.amp[p] > 0 {
            let f = hz * Self.ratios[p]
            guard f < sampleRate * 0.45 else { continue }
            let w = 2 * Float.pi * f / sampleRate
            s.cosW[p] = cosf(w)
            s.sinW[p] = sinf(w)
        }
    }

    static func factor(seconds: Float, rate: Float) -> Float {
        powf(0.001, 1 / max(1, seconds * rate))
    }

    private func tick(_ s: Slot) -> Float {
        var y: Float = 0
        var loudest: Float = 0
        for p in 0..<Self.partials where s.amp[p] > 0 {
            let r = s.re[p] * s.cosW[p] - s.im[p] * s.sinW[p]
            let i = s.re[p] * s.sinW[p] + s.im[p] * s.cosW[p]
            s.re[p] = r
            s.im[p] = i
            y += i * s.amp[p]
            s.amp[p] *= s.decay[p]
            loudest = max(loudest, s.amp[p])
        }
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
            if s.choke <= 0 { s.active = false; s.choking = false; return 0 }
            y *= s.choke
        }
        if loudest < 1e-5 { s.active = false; s.choking = false }
        return y
    }
}

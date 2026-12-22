// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Runs the phone Handpan (docs/ux-step-through.md, steps 3 to 5): the
// built-in HandpanVoice on its own small audio engine, MIDI out through the
// instrument router (App-generated MIDI, so "Trillium Instrument" and the
// direct sends), strike haptics, and on iPhone and iPad Core Motion for tilt
// expression and body taps. Everything starts when the instrument opens and
// stops, with every note ended, when it closes.

import Foundation
import SwiftUI
import TrillKit
#if canImport(AVFAudio)
import AVFAudio
#endif
#if os(iOS)
import CoreHaptics
import CoreMotion
import UIKit
#endif

/// One strike, for the ripple and glow on screen.
struct HandpanStrike: Identifiable, Equatable {
    let id = UUID()
    let pad: HandpanPad
    let velocity: UInt8
    let time: Date
}

#if canImport(AVFAudio)
/// The built-in voice on the default output (a mixable playback session on iOS).
final class HandpanAudio {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private(set) var voice: HandpanVoice?
    private(set) var lastError: String?

    var isRunning: Bool { engine.isRunning }

    func start() -> HandpanVoice? {
        if engine.isRunning, let v = voice { return v }
        #if os(iOS)
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? s.setPreferredIOBufferDuration(0.005)
            try s.setActive(true)
        } catch {
            lastError = error.localizedDescription
        }
        #endif
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48_000, channels: 2) else {
            lastError = "no audio format"
            return nil
        }
        let v = HandpanVoice(sampleRate: fmt.sampleRate)
        let n = AVAudioSourceNode(format: fmt) { silence, _, frames, list in
            let abl = UnsafeMutableAudioBufferListPointer(list)
            guard let first = abl.first?.mData,
                  Int(abl[0].mDataByteSize) >= Int(frames) * MemoryLayout<Float>.size else {
                silence.pointee = true
                return noErr
            }
            v.render(first.assumingMemoryBound(to: Float.self), frames: Int(frames))
            let bytes = Int(frames) * MemoryLayout<Float>.size
            for i in 1..<abl.count {
                if let d = abl[i].mData { memcpy(d, first, min(bytes, Int(abl[i].mDataByteSize))) }
            }
            silence.pointee = false
            return noErr
        }
        if let old = node { engine.detach(old) }
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: fmt)
        node = n
        voice = v
        do {
            engine.prepare()
            try engine.start()
            lastError = nil
            return v
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func stop() {
        engine.stop()
        if let n = node { engine.detach(n); node = nil }
        voice = nil
    }
}
#endif

@MainActor
final class HandpanEngine: ObservableObject {
    @Published var settings: PhoneHandpanSettings { didSet { settingsChanged(from: oldValue) } }
    @Published private(set) var handpan: PhoneHandpan
    @Published private(set) var strikes: [HandpanStrike] = []
    @Published private(set) var audioError: String?
    @Published private(set) var midiError: String?

    private weak var app: AppModel?
    private var running = false
    /// This screen turned App-generated MIDI on (and turns it off again).
    private var startedMIDI = false
    private var held: [HandpanPad: Int] = [:]
    private var lastExpression: (UInt8, UInt8)?
    private var impacts = ImpactDetector()
    /// Hold and stretch, per held pad.
    private struct Stretch {
        var since: Double
        /// Finger offset (points, down positive) when the stretch began.
        var origin: Double?
        var semitones = 0.0
    }
    private var stretches: [HandpanPad: Stretch] = [:]
    private var stretchNotes: [HandpanPad: UInt8] = [:]
    #if canImport(AVFAudio)
    private let audio = HandpanAudio()
    #endif
    #if os(iOS)
    private let motion = CMMotionManager()
    private var haptics: CHHapticEngine?
    #endif

    init() {
        let s = PhoneHandpanSettings.load()
        settings = s
        handpan = PhoneHandpan(settings: s)
    }

    // MARK: Lifecycle

    func start(app: AppModel) {
        self.app = app
        guard !running else { return }
        running = true
        applyOutput()
        #if os(iOS)
        startMotion()
        startHaptics()
        #endif
    }

    func stop() {
        guard running else { return }
        running = false
        allOff()
        #if os(iOS)
        motion.stopDeviceMotionUpdates()
        haptics?.stop()
        haptics = nil
        #endif
        #if canImport(AVFAudio)
        // Let the choke finish before the engine stops (no click).
        let a = audio
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { a.stop() }
        #endif
        if startedMIDI {
            startedMIDI = false
            app?.setInstrumentMIDI(false)
        }
        held = [:]
        stretches = [:]
        stretchNotes = [:]
        strikes = []
    }

    /// The app left the foreground: end notes, keep the setup.
    func pause() { allOff() }

    // MARK: Playing

    func press(_ pad: HandpanPad, velocity: UInt8) {
        held[pad, default: 0] += 1
        if stretches[pad] == nil {
            stretches[pad] = Stretch(since: ProcessInfo.processInfo.systemUptime)
            stretchNotes[pad] = UInt8(max(0, min(127, handpan.note(pad).midi)))
        }
        impacts.touched(at: ProcessInfo.processInfo.systemUptime)
        play(pad, velocity: velocity)
    }

    /// Finger movement while a pad is held: `dy` points from where it touched,
    /// positive down. With Hold and stretch on, after holding for a moment,
    /// up and down bend that field's pitch.
    func drag(_ pad: HandpanPad, dy: Double) {
        guard settings.holdStretch, held[pad] != nil, var st = stretches[pad] else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if st.origin == nil {
            guard now - st.since >= HandpanStretch.holdSeconds else { return }
            st.origin = dy
        }
        let semis = HandpanStretch.semitones(dy: dy - (st.origin ?? dy))
        if abs(semis - st.semitones) >= 0.02 || (semis == 0 && st.semitones != 0) {
            st.semitones = semis
            bend(pad, semitones: semis)
        }
        stretches[pad] = st
    }

    private func bend(_ pad: HandpanPad, semitones: Double) {
        let note = stretchNotes[pad] ?? UInt8(max(0, min(127, handpan.note(pad).midi)))
        if settings.output.playsBuiltIn { builtInVoice?.bend(note: note, semitones: semitones) }
        if settings.output.sendsMIDI { app?.output.send(handpan.pitchBend(semitones: semitones), from: .appGenerated) }
    }

    private func endStretch(_ pad: HandpanPad) {
        guard let st = stretches.removeValue(forKey: pad) else { stretchNotes[pad] = nil; return }
        if st.semitones != 0 { bend(pad, semitones: 0) }
        stretchNotes[pad] = nil
    }

    func release(_ pad: HandpanPad) {
        let n = (held[pad] ?? 1) - 1
        held[pad] = n > 0 ? n : nil
        if n <= 0 { endStretch(pad) }
        guard n <= 0, settings.output.sendsMIDI else { return }
        app?.output.send(handpan.noteOff(pad), from: .appGenerated)
    }

    private func play(_ pad: HandpanPad, velocity: UInt8) {
        let on = handpan.noteOn(pad, velocity: velocity)
        if settings.output.playsBuiltIn { builtInVoice?.handle(on) }
        if settings.output.sendsMIDI {
            // The previous strike of this field ends first so MIDI notes never hang.
            if held[pad] == nil || held[pad] == 1 { app?.output.send(handpan.noteOff(pad), from: .appGenerated) }
            app?.output.send(on, from: .appGenerated)
        }
        let now = Date()
        strikes.append(HandpanStrike(pad: pad, velocity: velocity, time: now))
        strikes.removeAll { now.timeIntervalSince($0.time) > 1.6 }
        if strikes.count > 32 { strikes.removeFirst(strikes.count - 32) }
        #if os(iOS)
        hapticStrike(velocity)
        #endif
    }

    func selectScale(_ id: String) {
        var s = settings
        s.select(scale: id)
        settings = s
    }

    private var builtInVoice: HandpanVoice? {
        #if canImport(AVFAudio)
        return audio.voice
        #else
        return nil
        #endif
    }

    private func allOff() {
        let off = handpan.allOff()
        for m in off { builtInVoice?.handle(m) }
        if settings.output.sendsMIDI || startedMIDI {
            for m in off { app?.output.send(m, from: .appGenerated) }
            app?.output.endNotes(from: .appGenerated)
        }
        held = [:]
        if stretches.values.contains(where: { $0.semitones != 0 }) || stretchNotes.isEmpty == false {
            if settings.output.sendsMIDI || startedMIDI { app?.output.send(handpan.pitchBend(semitones: 0), from: .appGenerated) }
        }
        stretches = [:]
        stretchNotes = [:]
    }

    // MARK: Settings and output

    private func settingsChanged(from old: PhoneHandpanSettings) {
        guard settings != old else { return }
        if settings.scaleID != old.scaleID || settings.dingMIDI != old.dingMIDI || settings.channel != old.channel {
            // Notes of the old layout end before the new one plays.
            if old.output.sendsMIDI {
                for m in handpan.allOff() { app?.output.send(m, from: .appGenerated) }
            }
            handpan.update(settings)
        } else {
            handpan.update(settings)
        }
        settings.save()
        if !settings.holdStretch, old.holdStretch {
            for pad in Array(stretches.keys) where (stretches[pad]?.semitones ?? 0) != 0 {
                bend(pad, semitones: 0)
                stretches[pad]?.semitones = 0
                stretches[pad]?.origin = nil
            }
        }
        if settings.output != old.output {
            if old.output.sendsMIDI && !settings.output.sendsMIDI {
                for m in handpan.allOff() { app?.output.send(m, from: .appGenerated) }
            }
            if running { applyOutput() }
        }
        if !settings.tilt, old.tilt {
            lastExpression = nil
            sendExpression(pitch: 0, roll: 0)
        }
    }

    private func applyOutput() {
        #if canImport(AVFAudio)
        if settings.output.playsBuiltIn {
            if audio.start() == nil { audioError = "Built-in audio could not start: \(audio.lastError ?? "unknown error")" } else { audioError = nil }
        } else {
            audio.stop()
            audioError = nil
        }
        #endif
        guard let app else { return }
        if settings.output.sendsMIDI {
            if !app.instrumentMIDIOn {
                app.setInstrumentMIDI(true)
                startedMIDI = app.instrumentMIDIOn
            }
            midiError = app.instrumentMIDIError
        } else {
            if startedMIDI {
                startedMIDI = false
                app.setInstrumentMIDI(false)
            }
            midiError = nil
        }
    }

    private func sendExpression(pitch: Double, roll: Double) {
        let e = PhoneHandpan.expression(pitch: pitch, roll: roll)
        if let last = lastExpression, abs(Int(last.0) - Int(e.brightness)) < 2, abs(Int(last.1) - Int(e.ring)) < 2 { return }
        lastExpression = (e.brightness, e.ring)
        let ms = handpan.expressionMessages(pitch: pitch, roll: roll)
        if settings.output.playsBuiltIn { for m in ms { builtInVoice?.handle(m) } }
        if settings.output.sendsMIDI { for m in ms { app?.output.send(m, from: .appGenerated) } }
    }

    #if os(iOS)
    // MARK: Motion and haptics (iPhone and iPad)

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let m else { return }
            Task { @MainActor in self?.motion(m) }
        }
    }

    private func motion(_ m: CMDeviceMotion) {
        guard running else { return }
        if settings.tilt { sendExpression(pitch: m.attitude.pitch, roll: m.attitude.roll) }
        if settings.bodyTaps {
            let a = m.userAcceleration
            let g = m.gravity
            if let v = impacts.sample(x: a.x, y: a.y, z: a.z, gravityX: g.x, gravityY: g.y, gravityZ: g.z,
                                      at: m.timestamp) {
                // A tap on the phone's body: an accent on the ding.
                play(.ding, velocity: v)
                if settings.output.sendsMIDI {
                    let off = handpan.noteOff(.ding)
                    let out = app?.output
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { out?.send(off, from: .appGenerated) }
                }
            }
        }
    }

    private func startHaptics() {
        guard settings.haptics, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = true
            e.resetHandler = { [weak e] in try? e?.start() }
            try e.start()
            haptics = e
        } catch {
            haptics = nil
        }
    }

    private func hapticStrike(_ velocity: UInt8) {
        guard settings.haptics else { return }
        if haptics == nil { startHaptics() }
        guard let e = haptics else { return }
        let v = Float(velocity) / 127
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.35 + 0.65 * v),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.45 + 0.4 * v),
        ], relativeTime: 0)
        if let p = try? CHHapticPattern(events: [event], parameters: []), let player = try? e.makePlayer(with: p) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }
    #endif
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Shared Swift synth engine for the Apple app: one AVAudioEngine + VoiceSlot
// serving Handpan, Hex 3-4-7, Motion, and incoming MIDI on the virtual
// CoreMIDI destination "Trillium Synth In".
//
// Voices conform to TrillKit's SynthVoice protocol (HandpanVoice and BellVoice
// today), keeping a clean seam so the Rust motion-synth FFI backend can plug
// in as a voice in a follow-up PR without changing audio or MIDI plumbing.

import Foundation
import SwiftUI
import TrillKit
#if canImport(AVFAudio)
import AVFAudio
#endif
#if canImport(CoreMIDI)
import CoreMIDI
#endif

@MainActor
final class AppSynthEngine: ObservableObject {
    @Published private(set) var voiceKind: SynthVoiceKind = .handpan
    @Published private(set) var isRunning = false
    @Published private(set) var midiInputActive = false
    @Published private(set) var lastError: String?
    @Published private(set) var midiInputError: String?

    /// Thread-safe voice slot shared between MIDI callbacks, UI instruments,
    /// and the real-time audio render block.
    let slot = VoiceSlot()

    private var activeUsers: Set<String> = []
    private var sampleRate: Double = 48_000

    #if canImport(AVFAudio)
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var configObserver: NSObjectProtocol?
    #endif

    #if canImport(CoreMIDI)
    private var midiDestination: AppMIDISynthDestination?

    /// Unique ID of "Trillium Synth In" for loop-prevention filtering.
    var midiDestinationUniqueID: MIDIUniqueID? { midiDestination?.uniqueID }
    #endif

    init() {
        #if canImport(AVFAudio)
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.activeUsers.isEmpty || self.midiInputActive else { return }
                self.restartAudio()
            }
        }
        #endif
    }

    deinit {
        #if canImport(AVFAudio)
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        #endif
    }

    // MARK: Lifecycle

    /// Acquire the shared synth for an instrument (e.g. "handpan", "hex", "motion").
    @discardableResult
    func acquire(user: String, voice: SynthVoiceKind? = nil) -> Bool {
        activeUsers.insert(user)
        if let voice {
            setVoice(voice)
        }
        return ensureAudioRunning()
    }

    /// Release the shared synth when an instrument closes. Keeps running if
    /// another instrument or "Trillium Synth In" is still active.
    func release(user: String) {
        activeUsers.remove(user)
        guard activeUsers.isEmpty && !midiInputActive else { return }
        #if canImport(AVFAudio)
        // Brief delay so any note choke finishes cleanly without a click.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.activeUsers.isEmpty, !self.midiInputActive else { return }
            self.stopAudio()
        }
        #endif
    }

    /// Switch the active built-in voice (Handpan or Bell).
    func setVoice(_ kind: SynthVoiceKind) {
        if voiceKind != kind || slot.current == nil {
            voiceKind = kind
            slot.install(kind.makeVoice(sampleRate: sampleRate))
        }
    }

    // MARK: Virtual CoreMIDI Destination ("Trillium Synth In")

    /// Expose the shared synth as a virtual CoreMIDI destination so external
    /// MIDI apps and controllers can play it directly. Incoming MIDI feeds
    /// only the synth slot and never echoes back to "Trillium Instrument".
    func startMIDIInput() {
        #if canImport(CoreMIDI)
        guard midiDestination == nil else { return }
        let targetSlot = slot
        do {
            let dest = try AppMIDISynthDestination(name: AppMIDISynthDestination.defaultName) { bytes in
                targetSlot.handle(bytes)
            }
            midiDestination = dest
            midiInputActive = true
            midiInputError = nil
            _ = ensureAudioRunning()
        } catch {
            midiInputActive = false
            midiInputError = error.localizedDescription
        }
        #endif
    }

    func stopMIDIInput() {
        #if canImport(CoreMIDI)
        midiDestination = nil
        midiInputActive = false
        if activeUsers.isEmpty {
            stopAudio()
        }
        #endif
    }

    // MARK: Playing

    func handle(_ bytes: [UInt8]) {
        slot.handle(bytes)
    }

    func bend(note: UInt8, semitones: Double) {
        if let hv = slot.current as? HandpanVoice {
            hv.bend(note: note, semitones: semitones)
        }
    }

    func silence() {
        slot.current?.silence()
    }

    var handpanVoice: HandpanVoice? {
        slot.current as? HandpanVoice
    }

    // MARK: Audio Engine

    @discardableResult
    private func ensureAudioRunning() -> Bool {
        #if canImport(AVFAudio)
        if engine.isRunning, slot.current != nil {
            isRunning = true
            return true
        }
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
        let resolvedRate = rate > 0 ? rate : 48_000
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: resolvedRate, channels: 2) else {
            lastError = "no audio format"
            isRunning = false
            return false
        }
        sampleRate = fmt.sampleRate
        if slot.current == nil {
            slot.install(voiceKind.makeVoice(sampleRate: sampleRate))
        }
        let s = slot
        let n = AVAudioSourceNode(format: fmt) { silence, _, frames, list in
            s.fill(list, frames: frames, silence: silence)
            return noErr
        }
        if let old = node { engine.detach(old) }
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: fmt)
        node = n
        do {
            engine.prepare()
            try engine.start()
            lastError = nil
            isRunning = true
            return true
        } catch {
            lastError = error.localizedDescription
            isRunning = false
            return false
        }
        #else
        return false
        #endif
    }

    private func stopAudio() {
        #if canImport(AVFAudio)
        engine.stop()
        if let n = node {
            engine.detach(n)
            node = nil
        }
        isRunning = false
        #endif
    }

    private func restartAudio() {
        #if canImport(AVFAudio)
        stopAudio()
        slot.install(voiceKind.makeVoice(sampleRate: sampleRate))
        _ = ensureAudioRunning()
        #endif
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Live microphone capture and state coordinator for the Analysis screen.
// Feeds mono float32 audio from AVAudioEngine into MusicAnalysisCore
// (trillium-dsp Rust FFI) and emits optional MIDI via AnalysisMIDIOutput.

import AVFoundation
import Foundation
import TrillKit

struct ChordHistoryEntry: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let timestamp: Date
}

struct KeyHistoryEntry: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let camelot: String
    let timestamp: Date
}

@MainActor
final class AnalysisSession: ObservableObject {
    @Published var snapshot = MusicAnalysisSnapshot()
    @Published var isLive = false
    @Published var statusLabel = "Ready"
    @Published var inputName = "Microphone"
    @Published var errorMessage: String?

    @Published var a4Hz: Float = 440 {
        didSet { core?.setA4Hz(a4Hz) }
    }
    @Published var midiNotesEnabled = true
    @Published var midiChordsEnabled = true

    @Published var pitchTrace: [Float] = Array(repeating: 0, count: 32)
    @Published var chordHistory: [ChordHistoryEntry] = []
    @Published var keyHistory: [KeyHistoryEntry] = []

    private var engine: AVAudioEngine?
    private var core: MusicAnalysisCore?
    #if canImport(CoreMIDI)
    private var midiOut: AnalysisMIDIOutput?
    #endif
    private var pollTimer: Timer?
    private var lastChordLabel = ""
    private var lastKeyLabel = ""

    deinit {
        pollTimer?.invalidate()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
    }

    func start() {
        guard !isLive else { return }
        errorMessage = nil
        requestMicrophonePermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                if granted {
                    self.startEngine()
                } else {
                    self.statusLabel = "Mic denied"
                    self.errorMessage = "Enable Microphone access in System Settings to analyze live audio."
                }
            }
        }
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let eng = engine {
            eng.inputNode.removeTap(onBus: 0)
            eng.stop()
        }
        engine = nil
        #if canImport(CoreMIDI)
        midiOut?.allNotesOff()
        #endif
        isLive = false
        statusLabel = "Paused"
    }

    func toggleLive() {
        if isLive { stop() } else { start() }
    }

    func resetHistory() {
        core?.reset()
        pitchTrace = Array(repeating: 0, count: 32)
        chordHistory = []
        keyHistory = []
        lastChordLabel = ""
        lastKeyLabel = ""
        snapshot = MusicAnalysisSnapshot()
    }

    private func requestMicrophonePermission(_ completion: @escaping @Sendable (Bool) -> Void) {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            completion(true)
        case .denied:
            completion(false)
        case .undetermined:
            session.requestRecordPermission { granted in
                completion(granted)
            }
        @unknown default:
            completion(false)
        }
        #elseif os(macOS)
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .denied, .restricted:
            completion(false)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                completion(granted)
            }
        @unknown default:
            completion(false)
        }
        #endif
    }

    private func startEngine() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
            )
            try session.setActive(true)
            if let port = session.currentRoute.inputs.first?.portName, !port.isEmpty {
                inputName = port
            } else {
                inputName = "Microphone"
            }
        } catch {
            errorMessage = "Audio session error: \(error.localizedDescription)"
            statusLabel = "Error"
            return
        }
        #else
        inputName = "Built-in microphone"
        #endif

        let eng = AVAudioEngine()
        let input = eng.inputNode
        let hwFormat = input.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            errorMessage = "No audio input device available."
            statusLabel = "No input"
            return
        }

        let sr = Float(hwFormat.sampleRate)
        let analyzer = MusicAnalysisCore(sampleRate: sr)
        analyzer.setA4Hz(a4Hz)
        self.core = analyzer

        #if canImport(CoreMIDI)
        if midiOut == nil {
            midiOut = AnalysisMIDIOutput()
        }
        #endif

        // Tap receives hardware-format PCM; push channel 0 directly with zero allocations.
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { buffer, _ in
            guard let ch0 = buffer.floatChannelData?[0] else { return }
            let frames = Int(buffer.frameLength)
            if frames > 0 {
                analyzer.push(samples: ch0, count: frames)
            }
        }

        do {
            eng.prepare()
            try eng.start()
            self.engine = eng
            self.isLive = true
            self.statusLabel = "Live"
            startPolling()
        } catch {
            input.removeTap(onBus: 0)
            errorMessage = "Could not start audio input: \(error.localizedDescription)"
            statusLabel = "Error"
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSnapshot()
            }
        }
    }

    private func refreshSnapshot() {
        guard let core else { return }
        let snap = core.snapshot()
        self.snapshot = snap

        #if canImport(CoreMIDI)
        midiOut?.update(
            snapshot: snap,
            emitNotes: midiNotesEnabled,
            emitChords: midiChordsEnabled
        )
        #endif

        // Update pitch trace bar (height encodes active confidence/energy)
        let levelNorm = max(0, min(1, (snap.rmsDbfs + 60.0) / 54.0))
        let traceVal: Float = snap.pitchDetected ? max(0.25, snap.pitchConfidence * levelNorm) : levelNorm * 0.25
        pitchTrace.removeFirst()
        pitchTrace.append(traceVal)

        // Update chord history (last 11 entries)
        if snap.chordDetected {
            let label = snap.chordLabel
            if label != "--" && label != lastChordLabel {
                lastChordLabel = label
                chordHistory.append(ChordHistoryEntry(label: label, timestamp: Date()))
                if chordHistory.count > 11 {
                    chordHistory.removeFirst(chordHistory.count - 11)
                }
            }
        }

        // Update key history
        if snap.keyDetected {
            let label = snap.keyLabel
            if label != "--" && label != lastKeyLabel {
                lastKeyLabel = label
                keyHistory.append(KeyHistoryEntry(label: label, camelot: snap.camelotCode, timestamp: Date()))
                if keyHistory.count > 6 {
                    keyHistory.removeFirst(keyHistory.count - 6)
                }
            }
        }
    }
}

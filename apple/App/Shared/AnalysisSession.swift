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
    private static let audioSessionUser = "analysis"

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
    private var coreSampleRate: Float = 0
    #if canImport(CoreMIDI)
    private var midiOut: AnalysisMIDIOutput?
    #endif
    private var pollTimer: Timer?
    private var engineConfigObserver: NSObjectProtocol?
    private var sessionObservers: [NSObjectProtocol] = []
    private var wantLive = false
    private var restartScheduled = false
    private var lastChordLabel = ""
    private var lastKeyLabel = ""

    deinit {
        pollTimer?.invalidate()
        let nc = NotificationCenter.default
        if let obs = engineConfigObserver {
            nc.removeObserver(obs)
        }
        for obs in sessionObservers {
            nc.removeObserver(obs)
        }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        AudioSessionCoordinator.shared.endRecording(user: Self.audioSessionUser)
    }

    func start() {
        guard !wantLive else { return }
        wantLive = true
        errorMessage = nil
        requestMicrophonePermission { [weak self] granted in
            Task { @MainActor in
                guard let self, self.wantLive else { return }
                if granted {
                    self.installSessionObserversIfNeeded()
                    self.startEngine()
                } else {
                    self.wantLive = false
                    self.isLive = false
                    self.statusLabel = "Mic denied"
                    self.errorMessage = "Enable Microphone access in System Settings to analyze live audio."
                }
            }
        }
    }

    func stop() {
        wantLive = false
        restartScheduled = false
        teardownEngine()
        removeSessionObservers()
        AudioSessionCoordinator.shared.endRecording(user: Self.audioSessionUser)
        #if canImport(CoreMIDI)
        midiOut?.allNotesOff()
        #endif
        isLive = false
        statusLabel = "Paused"
    }

    func toggleLive() {
        if wantLive || isLive { stop() } else { start() }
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

    private func teardownEngine() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let obs = engineConfigObserver {
            NotificationCenter.default.removeObserver(obs)
            engineConfigObserver = nil
        }
        if let eng = engine {
            eng.inputNode.removeTap(onBus: 0)
            eng.stop()
        }
        engine = nil
    }

    private func installSessionObserversIfNeeded() {
        #if os(iOS)
        guard sessionObservers.isEmpty else { return }
        let nc = NotificationCenter.default

        sessionObservers.append(nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.wantLive else { return }
                self.updateInputName()
                if !(self.engine?.isRunning ?? false) {
                    self.scheduleRestart()
                }
            }
        })

        sessionObservers.append(nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.teardownEngine()
                    self.isLive = false
                    if self.wantLive {
                        self.statusLabel = "Interrupted"
                    }
                case .ended:
                    if self.wantLive {
                        self.startEngine()
                    }
                @unknown default:
                    break
                }
            }
        })

        sessionObservers.append(nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.wantLive else { return }
                self.scheduleRestart()
            }
        })
        #endif
    }

    private func removeSessionObservers() {
        let nc = NotificationCenter.default
        for obs in sessionObservers {
            nc.removeObserver(obs)
        }
        sessionObservers.removeAll()
    }

    private func updateInputName() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if let port = session.currentRoute.inputs.first?.portName, !port.isEmpty {
            inputName = port
        } else {
            inputName = "Microphone"
        }
        #else
        inputName = "Built-in microphone"
        #endif
    }

    private func scheduleRestart() {
        guard wantLive, !restartScheduled else { return }
        restartScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.restartScheduled = false
            guard self.wantLive else { return }
            self.startEngine()
        }
    }

    private func startEngine() {
        teardownEngine()

        do {
            try AudioSessionCoordinator.shared.beginRecording(user: Self.audioSessionUser)
            updateInputName()
        } catch {
            errorMessage = "Audio session error: \(error.localizedDescription)"
            statusLabel = "Error"
            isLive = false
            return
        }

        let eng = AVAudioEngine()
        let input = eng.inputNode
        let hwFormat = input.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            AudioSessionCoordinator.shared.endRecording(user: Self.audioSessionUser)
            errorMessage = "No audio input device available."
            statusLabel = "No input"
            isLive = false
            return
        }

        let sr = Float(hwFormat.sampleRate)
        let analyzer: MusicAnalysisCore
        if let existing = core, abs(coreSampleRate - sr) < 1.0 {
            analyzer = existing
        } else {
            analyzer = MusicAnalysisCore(sampleRate: sr)
            analyzer.setA4Hz(a4Hz)
            self.core = analyzer
            self.coreSampleRate = sr
        }

        #if canImport(CoreMIDI)
        if midiOut == nil {
            midiOut = AnalysisMIDIOutput()
        }
        #endif

        // Tap receives hardware-format PCM; push channel 0 directly with zero allocations.
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            guard let ch0 = buffer.floatChannelData?[0] else { return }
            let frames = Int(buffer.frameLength)
            if frames > 0 {
                analyzer.push(samples: ch0, count: frames)
            }
        }

        engineConfigObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: eng,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleRestart()
            }
        }

        do {
            eng.prepare()
            try eng.start()
            self.engine = eng
            let running = eng.isRunning
            self.isLive = running
            self.statusLabel = running ? "Live" : "Stopped"
            self.errorMessage = nil
            if running {
                startPolling()
            }
        } catch {
            input.removeTap(onBus: 0)
            if let obs = engineConfigObserver {
                NotificationCenter.default.removeObserver(obs)
                engineConfigObserver = nil
            }
            AudioSessionCoordinator.shared.endRecording(user: Self.audioSessionUser)
            errorMessage = "Could not start audio input: \(error.localizedDescription)"
            statusLabel = "Error"
            isLive = false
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
        guard let eng = engine, eng.isRunning else {
            isLive = false
            if wantLive {
                statusLabel = "Stopped"
            }
            return
        }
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

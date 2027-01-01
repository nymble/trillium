// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Full-screen Motion test instrument (iPhone and iPad): roll across five
// zones with live tilt-note play, downbeat-only shake/tap strikes aligned
// with gravity, live angle/acceleration/trigger telemetry, and a 5-zone
// touch pad. Locks to its opening orientation while active and routes
// through the shared AppSynthEngine and MIDI bus.

import Combine
import SwiftUI
import TrillKit

#if os(iOS)
import CoreMotion
import UIKit

/// Reads Core Motion at 100 Hz on its own queue and feeds PhoneMotionInstrument;
/// audio goes directly to the shared AppSynthEngine and MIDI to RoutedOutput.
final class PhoneSensorsEngine: @unchecked Sendable {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "trillium.phone-sensors"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()
    private let lock = NSLock()
    private var instrument: PhoneMotionInstrument
    private let output: RoutedOutput
    private let voiceSlot: VoiceSlot?

    init(output: RoutedOutput, voiceSlot: VoiceSlot? = nil) {
        self.output = output
        self.voiceSlot = voiceSlot
        instrument = PhoneMotionInstrument(settings: PhoneMotionSettings.loadLiveTest())
    }

    var available: Bool { manager.isDeviceMotionAvailable }

    var state: PhoneMotionState { lock.lock(); defer { lock.unlock() }; return instrument.state }

    var settings: PhoneMotionSettings {
        get { lock.lock(); defer { lock.unlock() }; return instrument.settings }
        set {
            lock.lock()
            let ended = instrument.stop()
            instrument.settings = newValue
            lock.unlock()
            send(ended)
            newValue.saveLiveTest()
        }
    }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 100
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, _ in
            guard let self, let m = motion else { return }
            self.process(m)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        lock.lock()
        let ended = instrument.stop()
        lock.unlock()
        send(ended)
        output.endNotes(from: .phoneSensors)
    }

    func touchDown(x: Double, y: Double) {
        lock.lock()
        let m = instrument.touchDown(x: x, y: y)
        lock.unlock()
        send(m)
    }

    func touchUp() {
        lock.lock()
        let m = instrument.touchUp()
        lock.unlock()
        send(m)
    }

    private func process(_ m: CMDeviceMotion) {
        let a = m.userAcceleration
        let g = m.gravity
        lock.lock()
        let out = instrument.motion(
            pitch: m.attitude.pitch,
            roll: m.attitude.roll,
            userAccel: (a.x, a.y, a.z),
            gravity: (g.x, g.y, g.z),
            time: m.timestamp
        )
        lock.unlock()
        send(out)
    }

    private func send(_ messages: [[UInt8]]) {
        for b in messages {
            voiceSlot?.handle(b)
            output.send(b, from: .phoneSensors)
        }
    }
}

struct PhoneSensorsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var engine: PhoneSensorsEngine?
    @State private var state = PhoneMotionState()
    @State private var settings = PhoneMotionSettings.loadLiveTest()
    @State private var touching = false
    @State private var showOptions = false
    private let timer = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    var body: some View {
        let inst = PhoneMotionInstrument(settings: settings)
        let currentNote = NoteName.name(UInt8(inst.note(zone: state.zone)))

        ZStack {
            Color.Trillium.black.ignoresSafeArea()

            VStack(spacing: 16) {
                topBar

                // Big live current note + active zone bar
                VStack(spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(currentNote)
                            .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(state.sounding ? Color.Trillium.signal : Color.Trillium.warmWhite)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.triggerPhase.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(state.sounding ? Color.Trillium.signal : Color.Trillium.ashLight)
                            Text(settings.liveTiltNotes ? "Live tilt" : "Shake to strike")
                                .font(.caption2)
                                .foregroundStyle(Color.Trillium.ash)
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach(0..<PhoneMotionInstrument.zones, id: \.self) { z in
                            let n = inst.note(zone: z)
                            let selected = z == state.zone
                            Text(NoteName.name(UInt8(n)))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(selected ? Color.Trillium.warmWhite : Color.Trillium.ashLight)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(selected
                                              ? Color.Trillium.signal.opacity(state.sounding ? 0.9 : 0.42)
                                              : Color.Trillium.graphite)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(selected ? Color.Trillium.signal : Color.Trillium.warmWhite.opacity(0.08),
                                                lineWidth: selected ? 1.5 : 1)
                                )
                        }
                    }
                }
                .padding(.horizontal, 16)

                // Live telemetry readout strip (no Form re-renders)
                HStack(spacing: 10) {
                    telemetryTile(label: "Roll", value: String(format: "%+.1f°", state.rollDeg))
                    telemetryTile(label: "Pitch", value: String(format: "%+.1f°", state.pitchDeg))
                    telemetryTile(label: "Downbeat", value: String(format: "%+.2f g", state.downbeatG))
                    telemetryTile(label: "Strikes", value: "\(state.strikes)")
                }
                .padding(.horizontal, 16)

                if engine?.available == false {
                    Text("No motion sensors on this device — use the touch strip below.")
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.ashLight)
                }

                // Touch pad strip
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 18)
                        .fill(touching ? Color.Trillium.signal.opacity(0.28) : Color.Trillium.graphite)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(touching ? Color.Trillium.signal : Color.Trillium.warmWhite.opacity(0.08), lineWidth: 1)
                        )
                        .overlay(
                            VStack(spacing: 4) {
                                Text("Touch strip")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.Trillium.warmWhite)
                                Text("Left to right picks the note · higher is louder")
                                    .font(.caption)
                                    .foregroundStyle(Color.Trillium.ashLight)
                            }
                            .padding()
                        )
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                guard !touching else { return }
                                touching = true
                                engine?.touchDown(x: Double(v.location.x / max(1, geo.size.width)),
                                                  y: Double(v.location.y / max(1, geo.size.height)))
                            }
                            .onEnded { _ in
                                touching = false
                                engine?.touchUp()
                            })
                }
                .frame(minHeight: 110, maxHeight: 180)
                .padding(.horizontal, 16)

                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .padding(.bottom, 16)

            if showOptions {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { showOptions = false }
                optionsPanel
                    .frame(maxWidth: 380)
                    .padding(16)
            }
        }
        .foregroundStyle(Color.Trillium.warmWhite)
        .onAppear {
            InstrumentTeardown.noteOpened("motion")
            begin()
        }
        .onDisappear {
            // Let the dismissal finish first; see InstrumentTeardown.
            InstrumentTeardown.afterDismissal("motion") { end() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { begin() } else { end() }
        }
        .onChange(of: settings) { s in
            engine?.settings = s
            model.synth.setVoice(s.voice)
        }
        .onReceive(timer) { _ in
            if let s = engine?.state, s != state { state = s }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Motion")
            .accessibilityIdentifier("close-motion")
            .keyboardShortcut(.cancelAction)

            Spacer(minLength: 0)

            Button { showOptions.toggle() } label: {
                HStack(spacing: 8) {
                    Text("Motion")
                        .font(.headline)
                    Text("·")
                        .foregroundStyle(Color.Trillium.ashLight)
                    Text(NoteName.name(UInt8(settings.baseNote)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.Trillium.signal)
                    Text("·")
                        .foregroundStyle(Color.Trillium.ashLight)
                    Text(settings.voice.title)
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.ashLight)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(Color.Trillium.graphite.opacity(0.9)))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button { showOptions.toggle() } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Motion configuration")
        }
        .padding(.horizontal, 16)
    }

    private func telemetryTile(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color.Trillium.ashLight)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.Trillium.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.Trillium.graphite))
    }

    private var optionsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Motion Configuration")
                        .font(.headline)
                    Spacer()
                    Button("Done") { showOptions = false }
                        .buttonStyle(.trilliumSecondary)
                }

                Toggle("Live tilt note changes", isOn: $settings.liveTiltNotes)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Tilt zone width")
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.ashLight)
                    Picker("Tilt zone width", selection: Binding(
                        get: { settings.zoneDeg <= 10.0 },
                        set: { responsive in
                            settings.zoneDeg = responsive ? PhoneMotionInstrument.responsiveZoneDeg : PhoneMotionInstrument.zoneDeg
                            settings.hysteresisDeg = responsive ? PhoneMotionInstrument.responsiveHysteresisDeg : PhoneMotionInstrument.hysteresisDeg
                        }
                    )) {
                        Text("Responsive (9°)").tag(true)
                        Text("Wide (14°)").tag(false)
                    }
                    .pickerStyle(.segmented)
                }

                Toggle("Downbeat strikes from shaking", isOn: $settings.strikes)
                if settings.strikes {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: "Strike threshold %.2f g", settings.thresholdG))
                            .font(.caption)
                            .foregroundStyle(Color.Trillium.ashLight)
                        Slider(value: $settings.thresholdG, in: 0.2...1.5, step: 0.05)
                    }
                }

                Toggle("Tilt controllers (CC\(settings.pitchCC), CC\(settings.rollCC))", isOn: $settings.tiltControllers)

                Picker("Voice", selection: $settings.voice) {
                    ForEach(SynthVoiceKind.allCases) { v in
                        Text(v.title).tag(v)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Key")
                    Spacer()
                    Picker("Key", selection: $settings.baseNote) {
                        ForEach(Bell.keys, id: \.self) { Text(NoteName.name(UInt8($0))).tag($0) }
                    }
                    .labelsHidden()
                }

                HStack {
                    Text("MIDI channel")
                    Spacer()
                    Picker("MIDI channel", selection: $settings.channel) {
                        ForEach(0..<16, id: \.self) { Text("\($0 + 1)").tag($0) }
                    }
                    .labelsHidden()
                }
            }
            .padding(18)
        }
        .frame(maxHeight: 480)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.Trillium.warmWhite.opacity(0.1), lineWidth: 1))
    }

    private func begin() {
        if engine == nil { engine = model.phoneSensors }
        _ = model.synth.acquire(user: "motion", voice: settings.voice)
        UIApplication.shared.isIdleTimerDisabled = true
        OrientationLock.lock(.current)
        engine?.start()
    }

    private func end() {
        engine?.stop()
        touching = false
        model.synth.release(user: "motion")
        UIApplication.shared.isIdleTimerDisabled = false
        OrientationLock.unlock()
    }
}

#else

/// The phone sensors screen is for iPhone and iPad.
struct PhoneSensorsView: View {
    var body: some View {
        Text("Motion is available on iPhone and iPad.")
            .foregroundStyle(.secondary)
            .padding()
            .navigationTitle("Motion")
    }
}

#endif

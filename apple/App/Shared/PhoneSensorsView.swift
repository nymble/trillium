// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Settings › Phone sensors (experimental, iPhone and iPad): play an
// instrument with the phone itself. Roll picks one of five notes, a shake
// or tap of the phone strikes it, tilt can send two controllers, and a
// touch pad plays notes directly. Everything goes through the instrument
// router (source "Phone sensors"). Motion is read only while this screen
// is open and the app is in front, and the screen stays on meanwhile.
// Core Motion device motion needs no permission prompt.

import Combine
import SwiftUI
import TrillKit

#if os(iOS)
import CoreMotion
import UIKit

/// Reads Core Motion on its own queue and feeds the phone sensors
/// instrument; the screen polls `state`. Not main-actor bound, so the
/// motion handler never waits for the UI.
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

    init(output: RoutedOutput) {
        self.output = output
        instrument = PhoneMotionInstrument(settings: PhoneMotionSettings.load())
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
            newValue.save()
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
        lock.lock()
        let out = instrument.motion(pitch: m.attitude.pitch, roll: m.attitude.roll,
                                    userAccel: (a.x, a.y, a.z), time: m.timestamp)
        lock.unlock()
        send(out)
    }

    private func send(_ messages: [[UInt8]]) {
        for b in messages { output.send(b, from: .phoneSensors) }
    }
}

struct PhoneSensorsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var engine: PhoneSensorsEngine?
    @State private var state = PhoneMotionState()
    @State private var settings = PhoneMotionSettings.load()
    @State private var touching = false
    private let timer = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Text("Experimental. Hold the phone flat, roll it left or right to pick one of five notes, then shake or tap it to play. Tilt can shape the instrument too. Works only while this screen is open.")
                    .font(.callout)
                if engine?.available == false {
                    Text("This device has no motion sensors. The touch pad still plays.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Now") {
                HStack(spacing: 6) {
                    ForEach(0..<PhoneMotionInstrument.zones, id: \.self) { z in
                        let n = PhoneMotionInstrument(settings: settings).note(zone: z)
                        Text(NoteName.name(UInt8(n)))
                            .font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .fill(z == state.zone ? Color.accentColor.opacity(state.sounding ? 0.6 : 0.3) : Color.secondary.opacity(0.12)))
                    }
                }
                LabeledContent("Roll / pitch", value: String(format: "%+.0f° / %+.0f°", state.rollDeg, state.pitchDeg))
                LabeledContent("Shake", value: String(format: "%.2f g (strike at %.2f g)", state.shakeG, settings.thresholdG))
                LabeledContent("Last note", value: state.lastNote.map { "\(NoteName.name(UInt8($0))) · velocity \(state.lastVelocity ?? 0)" } ?? "None yet")
                LabeledContent("Strikes", value: "\(state.strikes)")
            }

            Section {
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 12)
                        .fill(touching ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.12))
                        .overlay(Text("Touch to play · left to right picks the note · higher is louder")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding())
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
                .frame(height: 160)
            } header: {
                Text("Touch pad")
            }

            Section {
                Toggle("Strikes from shaking or tapping", isOn: $settings.strikes)
                if settings.strikes {
                    VStack(alignment: .leading) {
                        Text(String(format: "Strike threshold %.2f g", settings.thresholdG)).font(.callout)
                        Slider(value: $settings.thresholdG, in: 0.2...1.5, step: 0.05)
                    }
                }
                Toggle("Tilt as controllers (CC\(settings.pitchCC) pitch, CC\(settings.rollCC) roll)", isOn: $settings.tiltControllers)
                Picker("Key", selection: $settings.baseNote) {
                    ForEach(Bell.keys, id: \.self) { Text(NoteName.name(UInt8($0))).tag($0) }
                }
                Picker("MIDI channel", selection: $settings.channel) {
                    ForEach(0..<16, id: \.self) { Text("\($0 + 1)").tag($0) }
                }
            } header: {
                Text("Configuration")
            }

            Section {
                let dests = model.routerConfig.destinations(from: .phoneSensors).filter(\.isAvailable)
                LabeledContent("Plays on", value: dests.isEmpty ? "Nothing" : dests.map(\.title).joined(separator: ", "))
                NavigationLink("Change output", value: SettingsPage.output)
            } header: {
                Text("Output")
            }
        }
        .formStyle(.grouped)
        .trilliumGround()
        .navigationTitle("Phone sensors")
        .onAppear { begin() }
        .onDisappear { end() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { begin() } else { end() }
        }
        .onChange(of: settings) { s in engine?.settings = s }
        .onReceive(timer) { _ in
            if let s = engine?.state, s != state { state = s }
        }
    }

    private func begin() {
        if engine == nil { engine = model.phoneSensors }
        model.phoneSensorsVisible = true
        UIApplication.shared.isIdleTimerDisabled = true
        engine?.start()
    }

    private func end() {
        engine?.stop()
        touching = false
        model.phoneSensorsVisible = false
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

#else

/// The phone sensors screen is for iPhone and iPad.
struct PhoneSensorsView: View {
    var body: some View {
        Text("Phone sensors are available on iPhone and iPad.")
            .foregroundStyle(.secondary)
            .padding()
            .navigationTitle("Phone sensors")
    }
}

#endif

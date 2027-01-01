// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Compact Harmonic-Wicki Hybrid (3-4-7) flat-top hex instrument:
// 7 columns x 5 rows (35 keys), landscape-locked on iOS while open,
// ~20 pt palm edge padding, 15% touch overlap for smooth slide/glissando,
// and interval-role colour coding (roots in signal orange, 5ths in warm amber).
// The grid fills the full height; close and configuration sit beside it, and
// every setting is in the configuration panel.

import SwiftUI
import TrillKit
#if os(iOS)
import CoreHaptics
import UIKit
#endif

@MainActor
final class HexEngine: ObservableObject {
    @Published var settings: HexSettings { didSet { settingsChanged(from: oldValue) } }
    @Published private(set) var layout: HexLayout
    @Published private(set) var activeKeys: Set<Int> = []
    @Published private(set) var audioError: String?
    @Published private(set) var midiError: String?

    private weak var app: AppModel?
    private var running = false
    private var startedMIDI = false
    /// Active finger count per key ID so overlapping fingers never leave stuck notes.
    private var heldCounts: [Int: Int] = [:]
    private var keyMIDIs: [Int: UInt8] = [:]

    #if os(iOS)
    private var haptics: CHHapticEngine?
    #endif

    init() {
        let s = HexSettings.load()
        settings = s
        layout = HexLayout(transpose: s.transpose)
    }

    func start(app: AppModel) {
        self.app = app
        guard !running else { return }
        running = true
        applyOutput()
        #if os(iOS)
        startHaptics()
        #endif
    }

    func stop() {
        guard running else { return }
        running = false
        allOff()
        #if os(iOS)
        haptics?.stop()
        haptics = nil
        #endif
        app?.synth.release(user: "hex")
        if startedMIDI {
            startedMIDI = false
            app?.setInstrumentMIDI(false)
        }
    }

    func pause() { allOff() }

    func press(_ key: HexKey, velocity: UInt8) {
        let count = heldCounts[key.id, default: 0] + 1
        heldCounts[key.id] = count
        keyMIDIs[key.id] = key.midi
        activeKeys.insert(key.id)

        let ch = UInt8(max(0, min(15, settings.channel)))
        let v = max(1, min(127, velocity))
        let msg: [UInt8] = [0x90 | ch, key.midi & 0x7F, v]
        if settings.output.playsBuiltIn { app?.synth.handle(msg) }
        if settings.output.sendsMIDI { app?.output.send(msg, from: .appGenerated) }
        #if os(iOS)
        hapticStrike(v)
        #endif
    }

    func release(_ key: HexKey) {
        guard let count = heldCounts[key.id] else { return }
        if count > 1 {
            heldCounts[key.id] = count - 1
            return
        }
        heldCounts.removeValue(forKey: key.id)
        let midi = keyMIDIs.removeValue(forKey: key.id) ?? key.midi
        activeKeys.remove(key.id)

        let ch = UInt8(max(0, min(15, settings.channel)))
        let msg: [UInt8] = [0x80 | ch, midi & 0x7F, 0]
        if settings.output.playsBuiltIn { app?.synth.handle(msg) }
        if settings.output.sendsMIDI { app?.output.send(msg, from: .appGenerated) }
    }

    private func allOff() {
        let ch = UInt8(max(0, min(15, settings.channel)))
        for (_, midi) in keyMIDIs {
            let msg: [UInt8] = [0x80 | ch, midi & 0x7F, 0]
            if settings.output.playsBuiltIn { app?.synth.handle(msg) }
            if settings.output.sendsMIDI || startedMIDI { app?.output.send(msg, from: .appGenerated) }
        }
        if settings.output.sendsMIDI || startedMIDI {
            app?.output.endNotes(from: .appGenerated)
        }
        heldCounts = [:]
        keyMIDIs = [:]
        activeKeys = []
    }

    private func settingsChanged(from old: HexSettings) {
        guard settings != old else { return }
        if settings.transpose != old.transpose || settings.channel != old.channel {
            allOff()
            layout = HexLayout(transpose: settings.transpose)
        }
        if settings.voice != old.voice, running, settings.output.playsBuiltIn {
            app?.synth.setVoice(settings.voice)
        }
        settings.save()
        if settings.output != old.output, running {
            if old.output.sendsMIDI && !settings.output.sendsMIDI { allOff() }
            applyOutput()
        }
    }

    private func applyOutput() {
        guard let app else { return }
        if settings.output.playsBuiltIn {
            if !app.synth.acquire(user: "hex", voice: settings.voice) {
                audioError = "Built-in audio could not start: \(app.synth.lastError ?? "unknown error")"
            } else {
                audioError = nil
            }
        } else {
            app.synth.release(user: "hex")
            audioError = nil
        }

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

    #if os(iOS)
    private func startHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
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
        if haptics == nil { startHaptics() }
        guard let e = haptics else { return }
        let v = Float(velocity) / 127
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.3 + 0.6 * v),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5 + 0.35 * v),
        ], relativeTime: 0)
        if let p = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? e.makePlayer(with: p) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }
    #endif
}

struct PhoneHexView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var engine = HexEngine()
    @State private var showOptions = false

    var body: some View {
        GeometryReader { geo in
            let safeW = max(0, geo.size.width - geo.safeAreaInsets.leading - geo.safeAreaInsets.trailing)
            // No bar above the grid: the grid uses the full height, and the
            // close and configuration controls sit in the side margins beside
            // it (or in a free band above it when the margins are narrow).
            let gridH = max(0, geo.size.height - geo.safeAreaInsets.top - geo.safeAreaInsets.bottom)
            let radius = CGFloat(HexLayout.hexRadius(width: Double(safeW), height: Double(gridH)))
            let sideMargin = max(0, (safeW - 11 * radius) / 2)
            let sideControls = sideMargin >= 56

            ZStack {
                Color.Trillium.black.ignoresSafeArea()

                ZStack {
                    HexGridCanvas(layout: engine.layout, activeKeys: engine.activeKeys)
                    HexTouchSurface(
                        layout: engine.layout,
                        slideMode: engine.settings.slideMode,
                        press: { key, vel in engine.press(key, velocity: vel) },
                        release: { key in engine.release(key) }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Hex 3-4-7 instrument, centered on \(engine.layout.centerNoteName)")
                    .accessibilityHint("Touch or slide across hexagons to play notes and chords")
                }
                .frame(width: safeW, height: gridH)
                .padding(.top, geo.safeAreaInsets.top)
                .padding(.bottom, geo.safeAreaInsets.bottom)
                .padding(.leading, geo.safeAreaInsets.leading)
                .padding(.trailing, geo.safeAreaInsets.trailing)

                controls(side: sideControls, margin: sideMargin, safeW: safeW, gridH: gridH, radius: radius)
                    .padding(.top, geo.safeAreaInsets.top)
                    .padding(.bottom, geo.safeAreaInsets.bottom)
                    .padding(.leading, geo.safeAreaInsets.leading)
                    .padding(.trailing, geo.safeAreaInsets.trailing)

                if let msg = engine.audioError ?? engine.midiError {
                    VStack {
                        Spacer()
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(Color.Trillium.warmWhite)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(Color.Trillium.signal.opacity(0.9)))
                            .padding(.bottom, max(12, geo.safeAreaInsets.bottom))
                    }
                }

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
        }
        .ignoresSafeArea()
        .foregroundStyle(Color.Trillium.warmWhite)
        .onAppear {
            InstrumentTeardown.noteOpened("hex")
            engine.start(app: model)
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = true
            OrientationLock.lock(.landscape)
            #endif
        }
        .onDisappear {
            // Let the dismissal finish first; see InstrumentTeardown.
            engine.pause()
            InstrumentTeardown.afterDismissal("hex") {
                engine.stop()
                #if os(iOS)
                UIApplication.shared.isIdleTimerDisabled = false
                OrientationLock.unlock()
                #endif
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { engine.pause() }
        }
    }

    /// Close on the left, configuration on the right. Beside the grid when
    /// the side margins are wide enough; otherwise small controls in the
    /// top corners, in the band above a width-limited grid. Every setting,
    /// including the center note, is in the configuration panel.
    @ViewBuilder private func controls(side: Bool, margin: CGFloat, safeW: CGFloat, gridH: CGFloat, radius: CGFloat) -> some View {
        if side {
            HStack(spacing: 0) {
                closeButton
                    .frame(width: margin)
                Spacer(minLength: 0)
                optionsButton
                    .frame(width: margin)
            }
        } else {
            let gridSpan = CGFloat(5.5 * 3.0.squareRoot()) * radius
            let band = max(0, (gridH - gridSpan) / 2)
            VStack {
                HStack(spacing: 8) {
                    closeButton
                    Spacer(minLength: 0)
                    optionsButton
                }
                .padding(.horizontal, 8)
                .padding(.top, max(4, min(band - 40, 8)))
                Spacer(minLength: 0)
            }
        }
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.headline)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
                .background(Circle().fill(Color.Trillium.graphite.opacity(0.9)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close Hex 3-4-7")
        .accessibilityIdentifier("close-hex")
        .keyboardShortcut(.cancelAction)
    }

    /// Opens the configuration panel with every Hex setting.
    private var optionsButton: some View {
        Button { showOptions.toggle() } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.headline)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
                .background(Circle().fill(Color.Trillium.graphite.opacity(0.9)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hex configuration, centered on \(engine.layout.centerNoteName), \(engine.settings.voice.title)")
        .accessibilityIdentifier("hex-options")
    }

    private var optionsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Hex 3-4-7 Configuration")
                    .font(.headline)
                Spacer()
                Button("Done") { showOptions = false }
                    .buttonStyle(.trilliumSecondary)
            }

            HStack {
                Text("Center note")
                Spacer()
                Button("−") { engine.settings.transpose = max(-12, engine.settings.transpose - 1) }
                    .buttonStyle(.trilliumSecondary)
                Text(engine.layout.centerNoteName)
                    .font(.headline.monospacedDigit())
                    .frame(minWidth: 44)
                Button("+") { engine.settings.transpose = min(12, engine.settings.transpose + 1) }
                    .buttonStyle(.trilliumSecondary)
                if engine.settings.transpose != 0 {
                    Button("C4") { engine.settings.transpose = 0 }
                        .buttonStyle(.trilliumSecondary)
                }
            }

            Picker("Voice", selection: $engine.settings.voice) {
                ForEach(SynthVoiceKind.allCases) { v in
                    Text(v.title).tag(v)
                }
            }
            .pickerStyle(.segmented)

            Toggle("Slide / glissando across keys", isOn: $engine.settings.slideMode)

            Picker("Output", selection: $engine.settings.output) {
                ForEach(HandpanOutput.allCases, id: \.self) { o in
                    Text(o == .builtIn ? "Device" : (o == .midi ? "MIDI" : "Both")).tag(o)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("MIDI channel")
                Spacer()
                Picker("MIDI channel", selection: $engine.settings.channel) {
                    ForEach(0..<16, id: \.self) { Text("\($0 + 1)").tag($0) }
                }
                .labelsHidden()
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.Trillium.warmWhite.opacity(0.1), lineWidth: 1))
    }
}

/// Draws the 7x5 flat-top hexagonal keyboard with interval-role colouring.
struct HexGridCanvas: View {
    var layout: HexLayout
    var activeKeys: Set<Int>

    private static let fifthFill = Color.Trillium.amber

    var body: some View {
        Canvas { context, size in
            let w = Double(size.width)
            let h = Double(size.height)
            let r = HexLayout.hexRadius(width: w, height: h)
            guard r > 4 else { return }
            let visualR = r * 0.93

            for key in layout.keys {
                let c = HexLayout.center(col: key.col, row: key.row, width: w, height: h)
                let verts = HexLayout.vertices(center: c, radius: visualR)
                var path = Path()
                if let first = verts.first {
                    path.move(to: CGPoint(x: first.x, y: first.y))
                    for pt in verts.dropFirst() {
                        path.addLine(to: CGPoint(x: pt.x, y: pt.y))
                    }
                    path.closeSubpath()
                }

                let isActive = activeKeys.contains(key.id)
                let fill: Color
                let stroke: Color
                let labelColor: Color

                switch key.role {
                case .root:
                    fill = isActive ? Color.Trillium.signal : Color.Trillium.signal.opacity(0.32)
                    stroke = Color.Trillium.signal.opacity(isActive ? 1.0 : 0.85)
                    labelColor = Color.Trillium.warmWhite
                case .fifth:
                    fill = isActive ? Self.fifthFill.opacity(0.85) : Self.fifthFill.opacity(0.18)
                    stroke = Self.fifthFill.opacity(isActive ? 1.0 : 0.55)
                    labelColor = isActive ? Color.Trillium.black : Color.Trillium.warmWhite
                case .other:
                    fill = isActive ? Color.Trillium.warmWhite.opacity(0.28) : Color.Trillium.graphite
                    stroke = Color.Trillium.warmWhite.opacity(isActive ? 0.9 : 0.14)
                    labelColor = Color.Trillium.warmWhite.opacity(isActive ? 1.0 : 0.85)
                }

                context.fill(path, with: .color(fill))
                context.stroke(path, with: .color(stroke), lineWidth: isActive ? 2.2 : 1.1)

                let fontSize = max(10, min(16, visualR * 0.42))
                let text = Text(key.noteName)
                    .font(.system(size: fontSize, weight: key.role == .root ? .bold : .medium, design: .rounded))
                    .foregroundColor(labelColor)
                context.draw(text, at: CGPoint(x: c.x, y: c.y), anchor: .center)
            }
        }
    }
}

#if os(iOS)
/// Multi-touch surface for the 3-4-7 hex grid with 15% hit-box overlap and
/// smooth slide/glissando tracking per finger.
struct HexTouchSurface: UIViewRepresentable {
    var layout: HexLayout
    var slideMode: Bool
    var press: (HexKey, UInt8) -> Void
    var release: (HexKey) -> Void

    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.isMultipleTouchEnabled = true
        v.backgroundColor = .clear
        v.surface = self
        return v
    }

    func updateUIView(_ v: TouchView, context: Context) { v.surface = self }

    final class TouchView: UIView {
        var surface: HexTouchSurface?
        private var touchKeys: [ObjectIdentifier: HexKey] = [:]

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let s = surface else { return }
            let w = Double(bounds.width), h = Double(bounds.height)
            for t in touches {
                let p = t.location(in: self)
                guard let key = s.layout.key(atX: Double(p.x), y: Double(p.y), width: w, height: h) else { continue }
                touchKeys[ObjectIdentifier(t)] = key
                s.press(key, PhoneHandpan.velocity(pressure: pressure(t)))
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let s = surface, s.slideMode else { return }
            let w = Double(bounds.width), h = Double(bounds.height)
            for t in touches {
                let id = ObjectIdentifier(t)
                let p = t.location(in: self)
                let hit = s.layout.key(atX: Double(p.x), y: Double(p.y), width: w, height: h)
                let prev = touchKeys[id]
                guard hit != prev else { continue }
                if let prev { s.release(prev) }
                if let hit {
                    touchKeys[id] = hit
                    s.press(hit, PhoneHandpan.velocity(pressure: pressure(t)))
                } else {
                    touchKeys.removeValue(forKey: id)
                }
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }

        private func end(_ touches: Set<UITouch>) {
            for t in touches {
                if let key = touchKeys.removeValue(forKey: ObjectIdentifier(t)) {
                    surface?.release(key)
                }
            }
        }

        private func pressure(_ t: UITouch) -> Double {
            if traitCollection.forceTouchCapability == .available, t.maximumPossibleForce > 0, t.force > 0 {
                return Double(t.force / t.maximumPossibleForce)
            }
            return max(0.25, min(1, 0.4 + (Double(t.majorRadius) - 14) / 30))
        }
    }
}
#else
/// Pointer press + slide/glissando on macOS.
struct HexTouchSurface: View {
    var layout: HexLayout
    var slideMode: Bool
    var press: (HexKey, UInt8) -> Void
    var release: (HexKey) -> Void
    @State private var current: HexKey?

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let hit = layout.key(atX: Double(v.location.x), y: Double(v.location.y),
                                             width: Double(geo.size.width), height: Double(geo.size.height))
                        if current == nil {
                            if let hit {
                                current = hit
                                press(hit, PhoneHandpan.velocity(pressure: nil))
                            }
                        } else if slideMode, hit != current {
                            if let prev = current { release(prev) }
                            current = hit
                            if let hit { press(hit, PhoneHandpan.velocity(pressure: nil)) }
                        }
                    }
                    .onEnded { _ in
                        if let prev = current { release(prev) }
                        current = nil
                    })
        }
    }
}
#endif

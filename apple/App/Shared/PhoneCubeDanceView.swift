// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Playable Douthett & Steinbach Cube Dance instrument:
// - 28 chords (12 major, 12 minor, 4 augmented) on the 12-hour pitch-class-sum ring.
// - Tap any chord node to play it; move to a neighbor to animate the single-semitone
//   voice-leading edge and display the exact voice that changed.

import SwiftUI
import TrillKit
#if os(iOS)
import CoreHaptics
import UIKit
#endif

@MainActor
final class CubeDanceEngine: ObservableObject {
    @Published var settings: CubeDanceSettings { didSet { settingsChanged(from: oldValue) } }
    @Published private(set) var activeNode: CubeDanceNode?
    @Published private(set) var previousNode: CubeDanceNode?
    @Published private(set) var lastStep: VoiceLeadingStep?
    @Published private(set) var animatedEdge: (from: String, to: String, progress: Double)?
    @Published private(set) var audioError: String?
    @Published private(set) var midiError: String?

    let graph = CubeDanceGraph.shared

    private weak var app: AppModel?
    private var running = false
    private var startedMIDI = false
    private var soundingMIDI: [UInt8] = []
    private var lastVoicingMIDI: [UInt8]?
    @Published private(set) var lastSelectedNode: CubeDanceNode?
    private var animationTimer: Timer?

    #if os(iOS)
    private var haptics: CHHapticEngine?
    #endif

    init() {
        settings = CubeDanceSettings.load()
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
        animationTimer?.invalidate()
        animationTimer = nil
        allOff()
        #if os(iOS)
        haptics?.stop()
        haptics = nil
        #endif
        app?.synth.release(user: "cubedance")
        if startedMIDI {
            startedMIDI = false
            app?.setInstrumentMIDI(false)
        }
    }

    func pause() { allOff() }

    func selectNode(_ node: CubeDanceNode, velocity: UInt8) {
        if activeNode == node && !soundingMIDI.isEmpty { return }

        let prev = lastSelectedNode
        let step: VoiceLeadingStep? = prev.flatMap { graph.voiceLeadingStep(from: $0, to: node) }

        let nextMIDI: [UInt8]
        if settings.smoothVoiceLeading {
            nextMIDI = graph.smoothVoicing(for: node, previousNode: prev, previousMIDI: lastVoicingMIDI, baseOctave: settings.baseOctave)
        } else {
            nextMIDI = graph.defaultVoicing(for: node, baseOctave: settings.baseOctave)
        }

        // Voice-leading delta when transitioning smoothly between sounding chords
        let prevSet = Set(soundingMIDI)
        let nextSet = Set(nextMIDI)
        for m in prevSet.subtracting(nextSet) { sendNoteOff(m) }
        for m in nextSet.subtracting(prevSet) { sendNoteOn(m, velocity: velocity) }
        if prevSet == nextSet {
            // Re-strike if same voicing was tapped again
            for m in nextMIDI { sendNoteOff(m); sendNoteOn(m, velocity: velocity) }
        }

        soundingMIDI = nextMIDI
        lastVoicingMIDI = nextMIDI
        previousNode = prev
        activeNode = node
        lastSelectedNode = node
        lastStep = step

        if let prev, step != nil {
            startEdgePulse(from: prev.id, to: node.id)
        } else {
            animatedEdge = nil
        }

        #if os(iOS)
        hapticStrike(velocity)
        #endif
    }

    func releasePointer() {
        guard !settings.latchMode else { return }
        for m in soundingMIDI { sendNoteOff(m) }
        soundingMIDI = []
        activeNode = nil
    }

    func clearLatch() {
        for m in soundingMIDI { sendNoteOff(m) }
        soundingMIDI = []
        activeNode = nil
    }

    private func startEdgePulse(from: String, to: String) {
        animationTimer?.invalidate()
        let start = Date()
        let duration = 0.45
        animatedEdge = (from: from, to: to, progress: 0.0)
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            Task { @MainActor [weak self] in
                guard let self else { timer.invalidate(); return }
                let t = min(1.0, Date().timeIntervalSince(start) / duration)
                if t >= 1.0 {
                    self.animatedEdge = (from: from, to: to, progress: 1.0)
                    timer.invalidate()
                    self.animationTimer = nil
                } else {
                    self.animatedEdge = (from: from, to: to, progress: t)
                }
            }
        }
    }

    private func sendNoteOn(_ midi: UInt8, velocity: UInt8) {
        let ch = UInt8(max(0, min(15, settings.channel)))
        let v = max(1, min(127, velocity))
        let msg: [UInt8] = [0x90 | ch, midi & 0x7F, v]
        if settings.output.playsBuiltIn { app?.synth.handle(msg) }
        if settings.output.sendsMIDI { app?.output.send(msg, from: .appGenerated) }
    }

    private func sendNoteOff(_ midi: UInt8) {
        let ch = UInt8(max(0, min(15, settings.channel)))
        let msg: [UInt8] = [0x80 | ch, midi & 0x7F, 0]
        if settings.output.playsBuiltIn { app?.synth.handle(msg) }
        if settings.output.sendsMIDI { app?.output.send(msg, from: .appGenerated) }
    }

    private func allOff() {
        for m in soundingMIDI { sendNoteOff(m) }
        if settings.output.sendsMIDI || startedMIDI {
            app?.output.endNotes(from: .appGenerated)
        }
        soundingMIDI = []
        activeNode = nil
    }

    private func settingsChanged(from old: CubeDanceSettings) {
        guard settings != old else { return }
        if settings.baseOctave != old.baseOctave || settings.channel != old.channel {
            allOff()
            lastVoicingMIDI = nil
        }
        if !settings.latchMode && old.latchMode {
            allOff()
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
            if !app.synth.acquire(user: "cubedance", voice: settings.voice) {
                audioError = "Built-in audio could not start: \(app.synth.lastError ?? "unknown error")"
            } else {
                audioError = nil
            }
        } else {
            app.synth.release(user: "cubedance")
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
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.25 + 0.55 * v),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55),
        ], relativeTime: 0)
        if let p = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? e.makePlayer(with: p) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }
    #endif
}

struct PhoneCubeDanceView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var engine = CubeDanceEngine()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color.Trillium.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                ZStack {
                    CubeDanceCanvas(
                        graph: engine.graph,
                        activeNode: engine.lastSelectedNode,
                        animatedEdge: engine.animatedEdge,
                        showAnnotations: engine.settings.showAnnotations
                    )
                    CubeDanceTouchSurface(
                        graph: engine.graph,
                        onHit: { node, vel in engine.selectNode(node, velocity: vel) },
                        onRelease: { engine.releasePointer() }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Cube Dance instrument")
                    .accessibilityHint("Tap any chord node to play, or move to a highlighted neighbor for single-semitone voice leading")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let msg = engine.audioError ?? engine.midiError {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.warmWhite)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }

        }
        .onAppear { engine.start(app: model) }
        .onDisappear { engine.stop() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { engine.pause() }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                Form {
                    Section("Voicing & Playability") {
                        Stepper("Base Octave: \(engine.settings.baseOctave)", value: $engine.settings.baseOctave, in: 3...5)
                        Toggle("Smooth ±1 st Voice Leading", isOn: $engine.settings.smoothVoiceLeading)
                        Toggle("Latch Chords (Hold Between Taps)", isOn: $engine.settings.latchMode)
                        Toggle("Voice-Leading Annotations", isOn: $engine.settings.showAnnotations)
                    }
                    Section("Instrument Output") {
                        Picker("Built-in Voice", selection: $engine.settings.voice) {
                            ForEach(SynthVoiceKind.allCases) { v in
                                Text(v.title).tag(v)
                            }
                        }
                        Picker("Output", selection: $engine.settings.output) {
                            ForEach(HandpanOutput.allCases, id: \.self) { o in
                                Text(o == .builtIn ? "Device" : (o == .midi ? "MIDI" : "Both")).tag(o)
                            }
                        }
                        .pickerStyle(.segmented)
                        Picker("MIDI Channel", selection: $engine.settings.channel) {
                            ForEach(0..<16, id: \.self) { Text("\($0 + 1)").tag($0) }
                        }
                    }
                }
                .trilliumGround()
                .navigationTitle("Cube Dance Configuration")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showSettings = false }
                    }
                }
            }
            .trilliumStage()
            #if os(macOS)
            .frame(minWidth: 420, minHeight: 420)
            #endif
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Cube Dance")
            .accessibilityIdentifier("cubedance-close")

            Spacer(minLength: 4)

            VStack(spacing: 2) {
                if let active = engine.lastSelectedNode {
                    HStack(spacing: 8) {
                        Text(active.fullName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.Trillium.warmWhite)
                        Text(active.noteNames)
                            .font(.caption.monospaced())
                            .foregroundStyle(Color.Trillium.ashLight)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                } else {
                    Text("Tap a chord · ↻ +1 st · ↺ −1 st")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.Trillium.ashLight)
                        .lineLimit(1)
                }
                if let step = engine.lastStep, engine.settings.showAnnotations {
                    Text(step.summary)
                        .font(.caption.weight(.bold).monospaced())
                        .foregroundStyle(Color.Trillium.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.Trillium.amber))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))

            Spacer(minLength: 4)

            if engine.settings.latchMode && engine.activeNode != nil {
                Button { engine.clearLatch() } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.Trillium.warmWhite)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.Trillium.signal))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop Latched Chord")
            }

            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cube Dance Configuration")
            .accessibilityIdentifier("cubedance-settings")
        }
    }
}

private struct CubeDanceCanvas: View {
    var graph: CubeDanceGraph
    var activeNode: CubeDanceNode?
    var animatedEdge: (from: String, to: String, progress: Double)?
    var showAnnotations: Bool

    var body: some View {
        Canvas { context, size in
            let w = Double(size.width), h = Double(size.height)
            guard w > 40, h > 40 else { return }
            let m = graph.ringMetrics(width: w, height: h)

            // Subtle reference ring through the augmented bridges
            let shorter = max(1, min(w, h) - 52)
            let rx = m.rMid * max(1, min(1.65, (w - 52) / shorter))
            let ry = m.rMid * max(1, min(1.65, (h - 52) / shorter))
            let ringRect = CGRect(x: m.cx - rx, y: m.cy - ry, width: rx * 2, height: ry * 2)
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Color.Trillium.warmWhite.opacity(0.06)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
            )

            let activeID = activeNode?.id
            let neighborIDs = Set(activeID.map { graph.neighbors(of: $0).map(\.id) } ?? [])

            // 1. All 48 single-semitone voice-leading edges
            for edge in graph.edges {
                guard let na = graph.node(id: edge.a), let nb = graph.node(id: edge.b) else { continue }
                let pa = graph.position(for: na, width: w, height: h)
                let pb = graph.position(for: nb, width: w, height: h)
                var line = Path()
                line.move(to: CGPoint(x: pa.x, y: pa.y))
                line.addLine(to: CGPoint(x: pb.x, y: pb.y))

                let touchesActive = (edge.a == activeID || edge.b == activeID)
                let stroke: Color
                let width: CGFloat
                if touchesActive {
                    stroke = edge.isAugmentedBridge ? Color.Trillium.amber : Color.Trillium.signal
                    width = 2.6
                } else if edge.isAugmentedBridge {
                    stroke = Color.Trillium.amber.opacity(0.28)
                    width = 1.2
                } else {
                    stroke = Color.Trillium.warmWhite.opacity(0.16)
                    width = 1.0
                }
                context.stroke(line, with: .color(stroke), lineWidth: width)
            }

            // 2. Animated pulse dot traveling along the last voice-leading edge
            if let anim = animatedEdge,
               let nFrom = graph.node(id: anim.from),
               let nTo = graph.node(id: anim.to) {
                let p0 = graph.position(for: nFrom, width: w, height: h)
                let p1 = graph.position(for: nTo, width: w, height: h)
                var activeLine = Path()
                activeLine.move(to: CGPoint(x: p0.x, y: p0.y))
                activeLine.addLine(to: CGPoint(x: p1.x, y: p1.y))
                context.stroke(activeLine, with: .color(Color.Trillium.signal), lineWidth: 3.4)

                let t = anim.progress
                let px = p0.x + (p1.x - p0.x) * t
                let py = p0.y + (p1.y - p0.y) * t
                let pr = max(5.0, m.nodeR * 0.36) * (1.2 - 0.3 * t)
                let pulse = Path(ellipseIn: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2))
                context.fill(pulse, with: .color(Color.Trillium.warmWhite))
            }

            // 3. Center legend inside the inner ring
            if showAnnotations && m.rIn > 55 {
                let title = Text(activeNode?.label ?? "Cube Dance")
                    .font(.system(size: max(13, min(22, m.rIn * 0.24)), weight: .bold, design: .rounded))
                    .foregroundColor(activeNode != nil ? Color.Trillium.warmWhite : Color.Trillium.ashLight)
                context.draw(title, at: CGPoint(x: m.cx, y: m.cy - 10), anchor: .center)

                let subText = activeNode?.noteNames ?? "28 chords · ±1 st"
                let sub = Text(subText)
                    .font(.system(size: max(10, min(13, m.rIn * 0.14)), weight: .medium, design: .monospaced))
                    .foregroundColor(Color.Trillium.ashLight)
                context.draw(sub, at: CGPoint(x: m.cx, y: m.cy + 12), anchor: .center)
            }

            // 4. All 28 chord nodes
            for node in graph.nodes {
                let p = graph.position(for: node, width: w, height: h)
                let isActive = (node.id == activeID)
                let isNeighbor = neighborIDs.contains(node.id)
                let baseR = node.quality == .augmented ? m.nodeR * 1.15 : m.nodeR
                let r = isActive ? baseR * 1.18 : (isNeighbor ? baseR * 1.06 : baseR)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                let circle = Path(ellipseIn: rect)

                let fill: Color
                switch node.quality {
                case .major:
                    fill = isActive ? Color.Trillium.signal : Color.Trillium.signal.opacity(isNeighbor ? 0.85 : 0.50)
                case .minor:
                    let slateBlue = Color(red: 0.23, green: 0.51, blue: 0.84)
                    fill = isActive ? slateBlue : slateBlue.opacity(isNeighbor ? 0.85 : 0.50)
                case .augmented:
                    fill = isActive ? Color.Trillium.amber : Color.Trillium.amber.opacity(isNeighbor ? 0.90 : 0.58)
                }

                let stroke: Color = isActive ? Color.Trillium.warmWhite : (isNeighbor ? Color.Trillium.warmWhite.opacity(0.8) : Color.Trillium.black.opacity(0.85))
                context.fill(circle, with: .color(fill))
                context.stroke(circle, with: .color(stroke), lineWidth: isActive ? 2.8 : (isNeighbor ? 1.8 : 1.2))

                let label = Text(node.label)
                    .font(.system(size: max(9, min(13, r * 0.62)), weight: .bold, design: .rounded))
                    .foregroundColor(node.quality == .augmented && !isActive ? Color.Trillium.black : .white)
                context.draw(label, at: CGPoint(x: p.x, y: p.y), anchor: .center)
            }
        }
    }
}

#if os(iOS)
private struct CubeDanceTouchSurface: UIViewRepresentable {
    var graph: CubeDanceGraph
    var onHit: (CubeDanceNode, UInt8) -> Void
    var onRelease: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.isMultipleTouchEnabled = false
        v.backgroundColor = .clear
        v.surface = self
        return v
    }

    func updateUIView(_ v: TouchView, context: Context) { v.surface = self }

    final class TouchView: UIView {
        var surface: CubeDanceTouchSurface?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { handle(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { handle(touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { surface?.onRelease() }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { surface?.onRelease() }

        private func handle(_ touches: Set<UITouch>) {
            guard let s = surface, let t = touches.first else { return }
            let p = t.location(in: self)
            if let node = s.graph.node(atX: Double(p.x), y: Double(p.y),
                                       width: Double(bounds.width), height: Double(bounds.height)) {
                s.onHit(node, PhoneHandpan.velocity(pressure: pressure(t)))
            }
        }

        private func pressure(_ t: UITouch) -> Double {
            if traitCollection.forceTouchCapability == .available, t.maximumPossibleForce > 0, t.force > 0 {
                return Double(t.force / t.maximumPossibleForce)
            }
            return max(0.35, min(1, 0.5 + (Double(t.majorRadius) - 14) / 30))
        }
    }
}
#else
private struct CubeDanceTouchSurface: View {
    var graph: CubeDanceGraph
    var onHit: (CubeDanceNode, UInt8) -> Void
    var onRelease: () -> Void

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if let node = graph.node(atX: Double(v.location.x), y: Double(v.location.y),
                                                 width: Double(geo.size.width), height: Double(geo.size.height)) {
                            onHit(node, PhoneHandpan.velocity(pressure: nil))
                        }
                    }
                    .onEnded { _ in
                        onRelease()
                    })
        }
    }
}
#endif

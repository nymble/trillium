// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Playable 12-TET triangular Tonnetz instrument:
// - Touch a vertex disc to play a single note.
// - Touch inside a triangle to play a major (upward) or minor (downward) triad.
// - Slide across a shared edge to perform a smooth P, L, or R transformation.

import SwiftUI
import TrillKit
#if os(iOS)
import CoreHaptics
import UIKit
#endif

/// Shared 12-hue pitch-class colour palette tuned for high contrast on Trillium's dark Stage ground.
enum PitchClassColor {
    private static let palette: [Color] = [
        Color(red: 1.00, green: 0.35, blue: 0.12), // C  - signal orange
        Color(red: 0.88, green: 0.52, blue: 0.16), // C#
        Color(red: 0.84, green: 0.66, blue: 0.16), // D
        Color(red: 0.62, green: 0.72, blue: 0.20), // Eb
        Color(red: 0.28, green: 0.70, blue: 0.34), // E
        Color(red: 0.17, green: 0.66, blue: 0.52), // F
        Color(red: 0.16, green: 0.62, blue: 0.70), // F#
        Color(red: 0.23, green: 0.51, blue: 0.84), // G
        Color(red: 0.39, green: 0.43, blue: 0.88), // Ab
        Color(red: 0.58, green: 0.38, blue: 0.83), // A
        Color(red: 0.77, green: 0.34, blue: 0.69), // Bb
        Color(red: 0.88, green: 0.32, blue: 0.46), // B
    ]

    static func color(for pc: Int) -> Color {
        palette[((pc % 12) + 12) % 12]
    }
}

@MainActor
final class TonnetzEngine: ObservableObject {
    @Published var settings: TonnetzSettings { didSet { settingsChanged(from: oldValue) } }
    @Published private(set) var layout: TonnetzLayout
    @Published private(set) var activeNodes: Set<TonnetzNode> = []
    @Published private(set) var activeTriangles: Set<TonnetzTriangle> = []
    @Published private(set) var currentChordLabel: String = "Touch a note or triangle"
    @Published private(set) var lastTransformationBadge: String?
    @Published private(set) var audioError: String?
    @Published private(set) var midiError: String?

    private weak var app: AppModel?
    private var running = false
    private var startedMIDI = false
    /// Reference count per MIDI pitch so overlapping fingers and smooth voice-leading never leave stuck notes.
    private var midiRefCounts: [UInt8: Int] = [:]
    /// Active MIDI notes owned by each touch identifier.
    private var touchMIDIs: [Int: [UInt8]] = [:]
    private var touchHits: [Int: TonnetzHit] = [:]

    #if os(iOS)
    private var haptics: CHHapticEngine?
    #endif

    init() {
        let s = TonnetzSettings.load()
        settings = s
        layout = TonnetzLayout(transpose: s.transpose, baseOctave: s.baseOctave)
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
        app?.synth.release(user: "tonnetz")
        if startedMIDI {
            startedMIDI = false
            app?.setInstrumentMIDI(false)
        }
    }

    func pause() { allOff() }

    func handleTouch(touchID: Int, hit: TonnetzHit?, velocity: UInt8) {
        let prevHit = touchHits[touchID]
        if prevHit == hit { return }

        guard let hit else {
            releaseTouch(touchID: touchID)
            return
        }

        let prevNotes = touchMIDIs[touchID] ?? []
        let nextNotes: [UInt8]

        switch hit {
        case .node(let node):
            nextNotes = [node.midi]
            currentChordLabel = "\(node.noteName) (\(node.fullNoteName))"
            lastTransformationBadge = nil
        case .triangle(let tri):
            if case .triangle(let prevTri) = prevHit {
                if let op = prevTri.transformation(to: tri) {
                    lastTransformationBadge = "\(op.rawValue) · \(prevTri.chordName) → \(tri.chordName)"
                } else {
                    lastTransformationBadge = nil
                }
                if settings.smoothVoiceLeading {
                    nextNotes = TonnetzLayout.smoothVoiceLeading(from: prevNotes, to: tri, baseOctave: settings.baseOctave)
                } else {
                    nextNotes = tri.midiNotes
                }
            } else {
                lastTransformationBadge = nil
                nextNotes = tri.midiNotes
            }
            currentChordLabel = tri.fullChordName
        }

        // Voice-leading delta: keep common tones sounding without re-triggering.
        let prevSet = Set(prevNotes)
        let nextSet = Set(nextNotes)
        let toStop = prevSet.subtracting(nextSet)
        let toStart = nextSet.subtracting(prevSet)

        for m in toStop { decrementMIDI(m) }
        for m in toStart { incrementMIDI(m, velocity: velocity) }

        touchHits[touchID] = hit
        touchMIDIs[touchID] = nextNotes
        rebuildActiveSets()

        #if os(iOS)
        if !toStart.isEmpty { hapticStrike(velocity) }
        #endif
    }

    func releaseTouch(touchID: Int) {
        touchHits.removeValue(forKey: touchID)
        if let notes = touchMIDIs.removeValue(forKey: touchID) {
            for m in notes { decrementMIDI(m) }
        }
        rebuildActiveSets()
    }

    private func rebuildActiveSets() {
        var nodes: Set<TonnetzNode> = []
        var tris: Set<TonnetzTriangle> = []
        for hit in touchHits.values {
            switch hit {
            case .node(let n): nodes.insert(n)
            case .triangle(let t): tris.insert(t)
            }
        }
        activeNodes = nodes
        activeTriangles = tris
    }

    private func incrementMIDI(_ midi: UInt8, velocity: UInt8) {
        let count = midiRefCounts[midi, default: 0] + 1
        midiRefCounts[midi] = count
        if count == 1 {
            let ch = UInt8(max(0, min(15, settings.channel)))
            let v = max(1, min(127, velocity))
            let msg: [UInt8] = [0x90 | ch, midi & 0x7F, v]
            if settings.output.playsBuiltIn { app?.synth.handle(msg) }
            if settings.output.sendsMIDI { app?.output.send(msg, from: .appGenerated) }
        }
    }

    private func decrementMIDI(_ midi: UInt8) {
        guard let count = midiRefCounts[midi] else { return }
        if count > 1 {
            midiRefCounts[midi] = count - 1
            return
        }
        midiRefCounts.removeValue(forKey: midi)
        let ch = UInt8(max(0, min(15, settings.channel)))
        let msg: [UInt8] = [0x80 | ch, midi & 0x7F, 0]
        if settings.output.playsBuiltIn { app?.synth.handle(msg) }
        if settings.output.sendsMIDI { app?.output.send(msg, from: .appGenerated) }
    }

    private func allOff() {
        let ch = UInt8(max(0, min(15, settings.channel)))
        for midi in midiRefCounts.keys {
            let msg: [UInt8] = [0x80 | ch, midi & 0x7F, 0]
            if settings.output.playsBuiltIn { app?.synth.handle(msg) }
            if settings.output.sendsMIDI || startedMIDI { app?.output.send(msg, from: .appGenerated) }
        }
        if settings.output.sendsMIDI || startedMIDI {
            app?.output.endNotes(from: .appGenerated)
        }
        midiRefCounts = [:]
        touchMIDIs = [:]
        touchHits = [:]
        activeNodes = []
        activeTriangles = []
    }

    private func settingsChanged(from old: TonnetzSettings) {
        guard settings != old else { return }
        if settings.transpose != old.transpose || settings.baseOctave != old.baseOctave || settings.channel != old.channel {
            allOff()
            layout = TonnetzLayout(transpose: settings.transpose, baseOctave: settings.baseOctave)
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
            if !app.synth.acquire(user: "tonnetz", voice: settings.voice) {
                audioError = "Built-in audio could not start: \(app.synth.lastError ?? "unknown error")"
            } else {
                audioError = nil
            }
        } else {
            app.synth.release(user: "tonnetz")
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
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
        ], relativeTime: 0)
        if let p = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? e.makePlayer(with: p) {
            try? player.start(atTime: CHHapticTimeImmediate)
        }
    }
    #endif
}

struct PhoneTonnetzView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var engine = TonnetzEngine()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color.Trillium.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                ZStack {
                    TonnetzCanvas(
                        layout: engine.layout,
                        activeNodes: engine.activeNodes,
                        activeTriangles: engine.activeTriangles,
                        showAnnotations: engine.settings.showAnnotations
                    )
                    TonnetzTouchSurface(
                        layout: engine.layout,
                        onTouch: { id, hit, vel in engine.handleTouch(touchID: id, hit: hit, velocity: vel) },
                        onRelease: { id in engine.releaseTouch(touchID: id) }
                    )
                    .accessibilityElement()
                    .accessibilityLabel("Tonnetz instrument")
                    .accessibilityHint("Touch vertices for single notes, triangles for major and minor triads, or slide across edges for P, L, and R moves")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let msg = engine.audioError ?? engine.midiError {
                VStack {
                    Spacer()
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.warmWhite)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(Color.Trillium.signal.opacity(0.9)))
                        .padding(.bottom, 12)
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
                    Section("Tuning & Register") {
                        Stepper("Base Octave: \(engine.settings.baseOctave)", value: $engine.settings.baseOctave, in: 3...5)
                        Stepper("Transpose: \(engine.settings.transpose >= 0 ? "+" : "")\(engine.settings.transpose) st",
                                value: $engine.settings.transpose, in: -6...6)
                    }
                    Section("Playability") {
                        Toggle("Smooth Voice Leading on Slides", isOn: $engine.settings.smoothVoiceLeading)
                        Toggle("Chord & P/L/R Annotations", isOn: $engine.settings.showAnnotations)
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
                .navigationTitle("Tonnetz Configuration")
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
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Tonnetz")
            .accessibilityIdentifier("tonnetz-close")

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Text(engine.currentChordLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .lineLimit(1)
                if let badge = engine.lastTransformationBadge {
                    Text(badge)
                        .font(.caption.weight(.bold).monospaced())
                        .foregroundStyle(Color.Trillium.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.Trillium.amber))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.Trillium.graphite))

            Spacer(minLength: 4)

            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tonnetz Configuration")
            .accessibilityIdentifier("tonnetz-settings")
        }
    }
}

private struct TonnetzCanvas: View {
    var layout: TonnetzLayout
    var activeNodes: Set<TonnetzNode>
    var activeTriangles: Set<TonnetzTriangle>
    var showAnnotations: Bool

    var body: some View {
        Canvas { context, size in
            let w = Double(size.width), h = Double(size.height)
            guard w > 20, h > 20 else { return }
            let nodeR = layout.nodeRadius(width: w, height: h)

            // 1. Triangles (major = warm tint, minor = cool tint, active = signal orange)
            for tri in layout.triangles {
                let p0 = layout.position(u: tri.vertices[0].u, v: tri.vertices[0].v, width: w, height: h)
                let p1 = layout.position(u: tri.vertices[1].u, v: tri.vertices[1].v, width: w, height: h)
                let p2 = layout.position(u: tri.vertices[2].u, v: tri.vertices[2].v, width: w, height: h)

                var path = Path()
                path.move(to: CGPoint(x: p0.x, y: p0.y))
                path.addLine(to: CGPoint(x: p1.x, y: p1.y))
                path.addLine(to: CGPoint(x: p2.x, y: p2.y))
                path.closeSubpath()

                let isActive = activeTriangles.contains(tri)
                let isPLRNeighbor = !isActive && activeTriangles.contains { $0.transformation(to: tri) != nil }

                let fill: Color
                let stroke: Color
                let lineW: CGFloat
                if isActive {
                    fill = Color.Trillium.signal.opacity(0.42)
                    stroke = Color.Trillium.signal
                    lineW = 2.6
                } else if isPLRNeighbor {
                    fill = Color.Trillium.amber.opacity(0.18)
                    stroke = Color.Trillium.amber.opacity(0.75)
                    lineW = 1.6
                } else if tri.isMajor {
                    fill = Color.Trillium.signal.opacity(0.08)
                    stroke = Color.Trillium.warmWhite.opacity(0.14)
                    lineW = 1.0
                } else {
                    fill = Color(red: 0.23, green: 0.51, blue: 0.84).opacity(0.09)
                    stroke = Color.Trillium.warmWhite.opacity(0.14)
                    lineW = 1.0
                }

                context.fill(path, with: .color(fill))
                context.stroke(path, with: .color(stroke), lineWidth: lineW)

                if showAnnotations {
                    let c = layout.centroid(of: tri, width: w, height: h)
                    let opTag = activeTriangles.compactMap { $0.transformation(to: tri)?.rawValue }.first
                    let label = opTag != nil ? "\(tri.chordName) (\(opTag!))" : tri.chordName
                    let text = Text(label)
                        .font(.system(size: max(9, min(13, nodeR * 0.62)), weight: isActive ? .bold : .medium, design: .rounded))
                        .foregroundColor(isActive ? Color.Trillium.warmWhite : (isPLRNeighbor ? Color.Trillium.amber : Color.Trillium.ashLight.opacity(0.85)))
                    context.draw(text, at: CGPoint(x: c.x, y: c.y), anchor: .center)
                }
            }

            // 2. Pitch-class vertex discs
            let activeTriNodeIDs = Set(activeTriangles.flatMap { $0.vertices.map(\.id) })
            for node in layout.nodes {
                let p = layout.position(u: node.u, v: node.v, width: w, height: h)
                let isDirectlyActive = activeNodes.contains(node)
                let isInActiveTri = activeTriNodeIDs.contains(node.id)
                let r = isDirectlyActive ? nodeR * 1.12 : nodeR
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                let circle = Path(ellipseIn: rect)

                let baseColor = PitchClassColor.color(for: node.pitchClass)
                context.fill(circle, with: .color(isDirectlyActive || isInActiveTri ? baseColor : baseColor.opacity(0.72)))
                context.stroke(
                    circle,
                    with: .color(isDirectlyActive || isInActiveTri ? Color.Trillium.warmWhite : Color.Trillium.black.opacity(0.85)),
                    lineWidth: isDirectlyActive || isInActiveTri ? 2.4 : 1.5
                )

                let label = Text(node.noteName)
                    .font(.system(size: max(10, min(14, nodeR * 0.7)), weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                context.draw(label, at: CGPoint(x: p.x, y: p.y), anchor: .center)
            }
        }
    }
}

#if os(iOS)
private struct TonnetzTouchSurface: UIViewRepresentable {
    var layout: TonnetzLayout
    var onTouch: (Int, TonnetzHit?, UInt8) -> Void
    var onRelease: (Int) -> Void

    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.isMultipleTouchEnabled = true
        v.backgroundColor = .clear
        v.surface = self
        return v
    }

    func updateUIView(_ v: TouchView, context: Context) { v.surface = self }

    final class TouchView: UIView {
        var surface: TonnetzTouchSurface?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { dispatch(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { dispatch(touches) }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }

        private func dispatch(_ touches: Set<UITouch>) {
            guard let s = surface else { return }
            let w = Double(bounds.width), h = Double(bounds.height)
            for t in touches {
                let p = t.location(in: self)
                let hit = s.layout.hitTest(x: Double(p.x), y: Double(p.y), width: w, height: h)
                let vel = PhoneHandpan.velocity(pressure: pressure(t))
                s.onTouch(ObjectIdentifier(t).hashValue, hit, vel)
            }
        }

        private func end(_ touches: Set<UITouch>) {
            for t in touches {
                surface?.onRelease(ObjectIdentifier(t).hashValue)
            }
        }

        private func pressure(_ t: UITouch) -> Double {
            if traitCollection.forceTouchCapability == .available, t.maximumPossibleForce > 0, t.force > 0 {
                return Double(t.force / t.maximumPossibleForce)
            }
            return max(0.3, min(1, 0.45 + (Double(t.majorRadius) - 14) / 30))
        }
    }
}
#else
private struct TonnetzTouchSurface: View {
    var layout: TonnetzLayout
    var onTouch: (Int, TonnetzHit?, UInt8) -> Void
    var onRelease: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let hit = layout.hitTest(x: Double(v.location.x), y: Double(v.location.y),
                                                 width: Double(geo.size.width), height: Double(geo.size.height))
                        onTouch(0, hit, PhoneHandpan.velocity(pressure: nil))
                    }
                    .onEnded { _ in
                        onRelease(0)
                    })
        }
    }
}
#endif

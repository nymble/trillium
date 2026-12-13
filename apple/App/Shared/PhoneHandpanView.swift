// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// The phone Handpan, full screen (docs/ux-step-through.md, step 4): a
// glowing disc with the ding in the middle and the tone fields around it.
// Multi-touch on iPhone and iPad (chords and fast rolls), a click or drag
// on the Mac. Strikes ripple and glow, and on iPhone a haptic tap answers
// each one. The scale, key and output are one tap away at the top.

import SwiftUI
import TrillKit
#if os(iOS)
import UIKit
#endif

struct PhoneHandpanView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var engine = HandpanEngine()

    var body: some View {
        ZStack {
            Color.Trillium.black.ignoresSafeArea()
            VStack(spacing: 12) {
                topBar
                Spacer(minLength: 0)
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    ZStack {
                        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion && engine.strikes.isEmpty)) { tl in
                            HandpanDisc(handpan: engine.handpan, strikes: engine.strikes, date: tl.date,
                                        labels: true, reduceMotion: reduceMotion)
                        }
                        HandpanTouchSurface(handpan: engine.handpan,
                                            press: { pad, v in engine.press(pad, velocity: v) },
                                            release: { pad in engine.release(pad) })
                            .accessibilityElement()
                            .accessibilityLabel("Handpan, \(engine.settings.title)")
                            .accessibilityHint("Touch the ding or a tone field to play")
                    }
                    .frame(width: side, height: side)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .padding(.horizontal, 12)
                Spacer(minLength: 0)
                footer
            }
            .padding(.vertical, 12)
        }
        .foregroundStyle(Color.Trillium.warmWhite)
        .onAppear {
            engine.start(app: model)
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = true
            #endif
        }
        .onDisappear {
            engine.stop()
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = false
            #endif
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { engine.pause() }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Handpan")
            .accessibilityIdentifier("close-handpan")
            .keyboardShortcut(.cancelAction)

            Spacer(minLength: 0)

            Menu {
                ForEach(HandpanScale.all) { s in
                    Button {
                        engine.selectScale(s.id)
                    } label: {
                        if s.id == engine.settings.scaleID {
                            Label(s.title(dingMIDI: s.ding.midi), systemImage: "checkmark")
                        } else {
                            Text(s.title(dingMIDI: s.ding.midi))
                        }
                    }
                }
                Picker("Key", selection: $engine.settings.dingMIDI) {
                    ForEach(Array(HandpanScale.dingRange), id: \.self) { m in
                        Text("Ding " + SpelledNote.ding(midi: m).name).tag(m)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(engine.settings.title).font(.headline)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Capsule().fill(Color.Trillium.graphite))
            }
            .fixedSize()
            .accessibilityLabel("Scale and key, \(engine.settings.title)")

            Spacer(minLength: 0)

            Menu {
                Picker("Play on", selection: $engine.settings.output) {
                    ForEach(HandpanOutput.allCases, id: \.self) { o in
                        Text(o.title(device: ThisDevice.name)).tag(o)
                    }
                }
                #if os(iOS)
                Toggle("Tilt shapes the tone", isOn: $engine.settings.tilt)
                Toggle("Tap the phone for the ding", isOn: $engine.settings.bodyTaps)
                Toggle("Haptics", isOn: $engine.settings.haptics)
                #endif
                Picker("MIDI channel", selection: $engine.settings.channel) {
                    ForEach(0..<16, id: \.self) { Text("Channel \($0 + 1)").tag($0) }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite))
            }
            .fixedSize()
            .accessibilityLabel("Instrument configuration")
        }
        .padding(.horizontal, 16)
    }

    private var footer: some View {
        VStack(spacing: 4) {
            if let e = engine.audioError ?? engine.midiError {
                Label(e, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Color.Trillium.amber)
                    .multilineTextAlignment(.center)
            }
            Text("Plays on " + engine.settings.output.title(device: ThisDevice.name))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.Trillium.ashLight)
            #if os(iOS)
            Text(engine.settings.tilt ? "Tilt away for a brighter tone, roll for a longer ring." : "Touch the ding or any tone field.")
                .font(.caption2).foregroundStyle(Color.Trillium.ash)
            #else
            Text("Click the ding or any tone field.")
                .font(.caption2).foregroundStyle(Color.Trillium.ash)
            #endif
        }
        .padding(.horizontal, 24)
    }
}

/// The drawn instrument: a dark steel disc with a warm rim, the ding and
/// tone fields with note names, and a glow plus a ripple for each strike.
struct HandpanDisc: View {
    var handpan: PhoneHandpan
    var strikes: [HandpanStrike]
    var date: Date
    var labels: Bool
    var reduceMotion: Bool

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let h = side / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = CGRect(x: c.x - h * 0.98, y: c.y - h * 0.98, width: side * 0.98, height: side * 0.98)

            // Outer glow and the shell.
            ctx.drawLayer { g in
                g.addFilter(.blur(radius: side * 0.03))
                g.stroke(Path(ellipseIn: disc), with: .color(Color.Trillium.signal.opacity(0.35)), lineWidth: side * 0.015)
            }
            ctx.fill(Path(ellipseIn: disc), with: .radialGradient(
                Gradient(colors: [Color.Trillium.graphite, Color.Trillium.black]),
                center: CGPoint(x: c.x - h * 0.2, y: c.y - h * 0.25), startRadius: 0, endRadius: h * 1.1))
            ctx.stroke(Path(ellipseIn: disc), with: .linearGradient(
                Gradient(colors: [Color.Trillium.amber.opacity(0.7), Color.Trillium.signal.opacity(0.5), Color.Trillium.rust.opacity(0.4)]),
                startPoint: CGPoint(x: disc.minX, y: disc.minY), endPoint: CGPoint(x: disc.maxX, y: disc.maxY)),
                lineWidth: max(1.5, side * 0.006))

            for place in handpan.places {
                let pc = CGPoint(x: c.x + place.x * h, y: c.y + place.y * h)
                let r = place.radius * h
                let isDing = place.pad == .ding
                // Fields are slightly oval along the radius, like hammered note fields.
                let rx = isDing ? r : r * 0.92
                let ry = isDing ? r : r * 1.04
                let field = Path(ellipseIn: CGRect(x: pc.x - rx, y: pc.y - ry, width: 2 * rx, height: 2 * ry))
                let glow = intensity(for: place.pad)

                ctx.fill(field, with: .radialGradient(
                    Gradient(colors: [Color.Trillium.graphite.opacity(0.9), Color.Trillium.black.opacity(0.9)]),
                    center: CGPoint(x: pc.x - rx * 0.3, y: pc.y - ry * 0.3), startRadius: 0, endRadius: max(rx, ry) * 1.2))
                if glow > 0.01 {
                    ctx.drawLayer { g in
                        g.addFilter(.blur(radius: r * 0.35))
                        g.fill(field, with: .color(Color.Trillium.signal.opacity(0.75 * glow)))
                    }
                    ctx.fill(field, with: .color(Color.Trillium.amber.opacity(0.28 * glow)))
                }
                ctx.stroke(field, with: .color((glow > 0.05 ? Color.Trillium.amber : Color.Trillium.ash).opacity(0.45 + 0.5 * glow)),
                           lineWidth: isDing ? 1.6 : 1.2)
                if isDing {
                    // The dimple of the ding.
                    let d = r * 0.32
                    ctx.stroke(Path(ellipseIn: CGRect(x: pc.x - d, y: pc.y - d, width: 2 * d, height: 2 * d)),
                               with: .color(Color.Trillium.ash.opacity(0.35)), lineWidth: 1)
                }
                if labels {
                    let size = isDing ? max(14, r * 0.34) : max(11, r * 0.42)
                    let text = Text(place.note.pitchName)
                        .font(.system(size: size, weight: .semibold, design: .rounded))
                        .foregroundColor(glow > 0.05 ? Color.Trillium.warmWhite : Color.Trillium.ashLight)
                    ctx.draw(text, at: CGPoint(x: pc.x, y: isDing ? pc.y + r * 0.58 : pc.y))
                }
            }

            // Ripples spreading from each recent strike.
            if !reduceMotion {
                for s in strikes {
                    let age = date.timeIntervalSince(s.time)
                    guard age >= 0, age < 1.2, let place = handpan.place(s.pad) else { continue }
                    let pc = CGPoint(x: c.x + place.x * h, y: c.y + place.y * h)
                    let rr = place.radius * h * (1 + age * 2.4)
                    let a = (1 - age / 1.2) * 0.7 * (0.4 + 0.6 * Double(s.velocity) / 127)
                    ctx.stroke(Path(ellipseIn: CGRect(x: pc.x - rr, y: pc.y - rr, width: 2 * rr, height: 2 * rr)),
                               with: .color(Color.Trillium.amber.opacity(a)), lineWidth: 1.5)
                }
            }
        }
    }

    /// Glow 0…1 for a pad from its recent strikes.
    private func intensity(for pad: HandpanPad) -> Double {
        var g = 0.0
        for s in strikes where s.pad == pad {
            let age = date.timeIntervalSince(s.time)
            guard age >= 0 else { continue }
            g = max(g, (0.4 + 0.6 * Double(s.velocity) / 127) * exp(-age / 0.45))
        }
        return min(1, g)
    }
}

#if os(iOS)
/// Real multi-touch: every finger strikes on its own, so chords and fast
/// rolls play exactly as touched. Velocity comes from force where the
/// screen senses it, otherwise from the contact size.
struct HandpanTouchSurface: UIViewRepresentable {
    var handpan: PhoneHandpan
    var press: (HandpanPad, UInt8) -> Void
    var release: (HandpanPad) -> Void

    func makeUIView(context: Context) -> TouchView {
        let v = TouchView()
        v.isMultipleTouchEnabled = true
        v.backgroundColor = .clear
        v.surface = self
        return v
    }

    func updateUIView(_ v: TouchView, context: Context) { v.surface = self }

    final class TouchView: UIView {
        var surface: HandpanTouchSurface?
        private var touchPads: [ObjectIdentifier: HandpanPad] = [:]

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let s = surface else { return }
            let side = Double(min(bounds.width, bounds.height))
            for t in touches {
                let p = t.location(in: self)
                let ox = (Double(bounds.width) - side) / 2, oy = (Double(bounds.height) - side) / 2
                guard let pad = s.handpan.pad(atPoint: Double(p.x) - ox, Double(p.y) - oy, size: side) else { continue }
                touchPads[ObjectIdentifier(t)] = pad
                s.press(pad, PhoneHandpan.velocity(pressure: pressure(t)))
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }

        private func end(_ touches: Set<UITouch>) {
            for t in touches {
                if let pad = touchPads.removeValue(forKey: ObjectIdentifier(t)) { surface?.release(pad) }
            }
        }

        private func pressure(_ t: UITouch) -> Double {
            if traitCollection.forceTouchCapability == .available, t.maximumPossibleForce > 0, t.force > 0 {
                return Double(t.force / t.maximumPossibleForce)
            }
            return max(0.2, min(1, 0.35 + (Double(t.majorRadius) - 14) / 30))
        }
    }
}
#else
/// Click or drag on the Mac: one strike per press.
struct HandpanTouchSurface: View {
    var handpan: PhoneHandpan
    var press: (HandpanPad, UInt8) -> Void
    var release: (HandpanPad) -> Void
    @State private var current: HandpanPad?

    var body: some View {
        GeometryReader { geo in
            let side = Double(min(geo.size.width, geo.size.height))
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard current == nil else { return }
                        let ox = (Double(geo.size.width) - side) / 2, oy = (Double(geo.size.height) - side) / 2
                        guard let pad = handpan.pad(atPoint: Double(v.location.x) - ox, Double(v.location.y) - oy, size: side)
                        else { return }
                        current = pad
                        press(pad, PhoneHandpan.velocity(pressure: nil))
                    }
                    .onEnded { _ in
                        if let pad = current { release(pad) }
                        current = nil
                    })
        }
    }
}
#endif

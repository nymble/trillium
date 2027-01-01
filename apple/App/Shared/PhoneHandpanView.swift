// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// The phone Handpan, full screen (docs/ux-step-through.md, step 4): a
// glowing disc with the ding in the middle and the tone fields around it.
// Multi-touch on iPhone and iPad (chords and fast rolls), a click or drag
// on the Mac. Strikes ripple and glow, and on iPhone a haptic tap answers
// each one. Close and configuration float over the top corners. The scale
// and key control sits in the free band below the disc when the window is
// taller than it is wide, or in the side margin beside the disc when the
// window is wider, and its panel opens in the same free area, so neither
// ever covers the disc, which is playable everywhere.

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
    @State private var showScales = false
    @State private var showOptions = false

    var body: some View {
        GeometryReader { geo in
            let chrome = HandpanChrome(size: geo.size, safeArea: geo.safeAreaInsets)
            ZStack {
                Color.Trillium.black
                ZStack {
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion && engine.strikes.isEmpty)) { tl in
                        HandpanDisc(handpan: engine.handpan, strikes: engine.strikes, date: tl.date,
                                    labels: true, reduceMotion: reduceMotion)
                    }
                    HandpanTouchSurface(handpan: engine.handpan,
                                        press: { pad, v in engine.press(pad, velocity: v) },
                                        release: { pad in engine.release(pad) },
                                        drag: { pad, dy in engine.drag(pad, dy: dy) })
                        .accessibilityElement()
                        .accessibilityLabel("Handpan, \(engine.settings.title)")
                        .accessibilityHint("Touch the ding or a tone field to play")
                }
                .frame(width: chrome.side, height: chrome.side)
                .position(chrome.discCenter)

                VStack(spacing: 8) {
                    topBar
                    Spacer(minLength: 0)
                    errorBanner
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .padding(geo.safeAreaInsets)

                scaleButton
                    .frame(maxWidth: chrome.scaleControlMaxWidth)
                    .position(chrome.scaleControlCenter)

                if showScales || showOptions {
                    Color.black.opacity(0.35)
                        .contentShape(Rectangle())
                        .onTapGesture { showScales = false; showOptions = false }
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)
                }
                if showScales {
                    // Opens in the free area next to the scale and key control.
                    scalePanel
                        .frame(maxWidth: chrome.panelMaxWidth, maxHeight: chrome.panelMaxHeight)
                        .padding(8)
                        .frame(width: chrome.panelArea.width, height: chrome.panelArea.height,
                               alignment: chrome.panelAlignment)
                        .position(x: chrome.panelArea.midX, y: chrome.panelArea.midY)
                }
                if showOptions {
                    optionsPanel
                        .frame(maxWidth: 360)
                        .padding(12)
                        .padding(geo.safeAreaInsets)
                }
            }
        }
        .ignoresSafeArea()
        .foregroundStyle(Color.Trillium.warmWhite)
        .onAppear {
            InstrumentTeardown.noteOpened("handpan")
            engine.start(app: model)
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = true
            // Lock to the orientation the instrument opened in.
            OrientationLock.lock(.current)
            #endif
        }
        .onDisappear {
            // Let the dismissal finish first; see InstrumentTeardown.
            engine.pause()
            InstrumentTeardown.afterDismissal("handpan") {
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

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Handpan")
            .accessibilityIdentifier("close-handpan")
            .keyboardShortcut(.cancelAction)

            Spacer(minLength: 0)

            Button {
                showScales = false
                showOptions.toggle()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.Trillium.graphite.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Instrument configuration")
            .accessibilityIdentifier("handpan-options")
        }
    }

    /// Scale and key: shows the current scale and ding, and opens the chips.
    /// Placed clear of the disc (see HandpanChrome).
    private var scaleButton: some View {
        Button {
            showOptions = false
            showScales.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(engine.settings.title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Image(systemName: showScales ? "chevron.down" : "chevron.up")
                    .font(.caption.weight(.bold))
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Capsule().fill(Color.Trillium.graphite.opacity(0.9)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Scale and key, \(engine.settings.title)")
        .accessibilityIdentifier("handpan-scale")
    }

    /// Scale and ding chips: one tap applies at once, with no menu animation.
    private var scalePanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Scale and key").font(.headline)
                    Spacer()
                    Button("Done") { showScales = false }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.Trillium.amber)
                }
                Text("Scale").font(.caption.weight(.semibold)).foregroundStyle(Color.Trillium.ashLight)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(HandpanScale.all) { s in
                        chip(s.name, selected: s.id == engine.settings.scaleID) { engine.selectScale(s.id) }
                    }
                }
                Text("Ding").font(.caption.weight(.semibold)).foregroundStyle(Color.Trillium.ashLight)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
                    ForEach(Array(HandpanScale.dingRange), id: \.self) { m in
                        chip(SpelledNote.ding(midi: m).name, selected: m == engine.settings.dingMIDI) {
                            engine.settings.dingMIDI = m
                        }
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.Trillium.ash.opacity(0.3)))
        }
    }

    private var optionsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Instrument configuration").font(.headline)
                    Spacer()
                    Button("Done") { showOptions = false }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.Trillium.amber)
                }
                Text("Play on").font(.caption.weight(.semibold)).foregroundStyle(Color.Trillium.ashLight)
                VStack(spacing: 6) {
                    ForEach(HandpanOutput.allCases, id: \.self) { o in
                        chip(o.title(device: ThisDevice.name), selected: o == engine.settings.output) {
                            engine.settings.output = o
                        }
                    }
                }
                Toggle("Flip layout", isOn: $engine.settings.flipped)
                #if os(iOS)
                Toggle("Tilt shapes the tone", isOn: $engine.settings.tilt)
                Toggle("Hold and stretch", isOn: $engine.settings.holdStretch)
                Toggle("Tap the phone for the ding", isOn: $engine.settings.bodyTaps)
                Toggle("Haptics", isOn: $engine.settings.haptics)
                #else
                Toggle("Hold and stretch", isOn: $engine.settings.holdStretch)
                #endif
                Stepper("MIDI channel \(engine.settings.channel + 1)", value: $engine.settings.channel, in: 0...15)
            }
            .tint(Color.Trillium.signal)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.Trillium.ash.opacity(0.3)))
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.Trillium.signal.opacity(0.85) : Color.Trillium.black.opacity(0.6)))
                .foregroundStyle(selected ? Color.Trillium.black : Color.Trillium.warmWhite)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Only shown when the built-in voice or MIDI out fails.
    @ViewBuilder private var errorBanner: some View {
        if let e = engine.audioError ?? engine.midiError {
            Label(e, systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(Color.Trillium.amber)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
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
    /// Vertical finger movement since the touch began, points, positive down.
    var drag: (HandpanPad, Double) -> Void = { _, _ in }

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
        private var touchStartY: [ObjectIdentifier: Double] = [:]

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let s = surface else { return }
            let side = Double(min(bounds.width, bounds.height))
            for t in touches {
                let p = t.location(in: self)
                let ox = (Double(bounds.width) - side) / 2, oy = (Double(bounds.height) - side) / 2
                guard let pad = s.handpan.pad(atPoint: Double(p.x) - ox, Double(p.y) - oy, size: side) else { continue }
                touchPads[ObjectIdentifier(t)] = pad
                touchStartY[ObjectIdentifier(t)] = Double(p.y)
                s.press(pad, PhoneHandpan.velocity(pressure: pressure(t)))
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let s = surface else { return }
            for t in touches {
                let id = ObjectIdentifier(t)
                guard let pad = touchPads[id], let y0 = touchStartY[id] else { continue }
                s.drag(pad, Double(t.location(in: self).y) - y0)
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { end(touches) }

        private func end(_ touches: Set<UITouch>) {
            for t in touches {
                touchStartY[ObjectIdentifier(t)] = nil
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
    /// Vertical pointer movement since the press began, points, positive down.
    var drag: (HandpanPad, Double) -> Void = { _, _ in }
    @State private var current: HandpanPad?

    var body: some View {
        GeometryReader { geo in
            let side = Double(min(geo.size.width, geo.size.height))
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if current != nil {
                            if let pad = current { drag(pad, Double(v.location.y - v.startLocation.y)) }
                            return
                        }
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

/// Where the Handpan disc, the scale and key control and its panel go.
/// The disc is playable everywhere inside its rim, so the control and the
/// panel stay outside it:
/// - taller than wide (iPhone and iPad portrait, the Mac sheet): the disc
///   keeps its full width and moves up under the top controls, and the
///   scale and key control sits centred in the band below the disc;
/// - wider than tall with room beside the disc (landscape): the disc stays
///   centred at full height, and the control sits in the right margin;
/// - nearly square: the control sits in the bottom trailing corner, and the
///   disc shrinks only as much as needed to clear it.
struct HandpanChrome {
    enum Placement { case below, beside, corner }

    let size: CGSize
    let safeArea: EdgeInsets
    let placement: Placement
    let side: CGFloat
    let discCenter: CGPoint

    /// Gap kept between the disc rim and any control.
    static let gap: CGFloat = 10
    /// Height of the close and configuration row at the top.
    static let topRow: CGFloat = 56
    static let controlHeight: CGFloat = 40

    init(size: CGSize, safeArea: EdgeInsets) {
        self.size = size
        self.safeArea = safeArea
        let w = size.width, h = size.height
        let full = max(0, min(w, h) - 4)
        let topLane = safeArea.top + Self.topRow
        let bottomLimit = h - safeArea.bottom - Self.gap

        if h >= w {
            placement = .below
            // Fit the playable rim (1.04 of the disc radius), not just the
            // drawn disc, between the top controls and the bottom band.
            let room = bottomLimit - Self.controlHeight - Self.gap - topLane
            side = max(0, min(full, room / 1.04))
            discCenter = CGPoint(x: w / 2, y: topLane + side / 2 * 1.04)
        } else {
            let sideMargin = (w - full) / 2
            if sideMargin >= 150 {
                placement = .beside
                side = full
                discCenter = CGPoint(x: w / 2, y: h / 2)
            } else {
                placement = .corner
                // Bottom trailing corner: the control spans x from
                // w - inset - cornerWidth to w - inset, y from
                // h - inset - controlHeight to h - inset. Keep the disc
                // (radius side / 2, hit area up to 1.04) away from the
                // control's inner top corner.
                let cornerWidth: CGFloat = 150
                let inset: CGFloat = 12
                let px = w - inset - cornerWidth - w / 2
                let py = h - safeArea.bottom - inset - Self.controlHeight - h / 2
                let clear = max(0, (px * px + py * py).squareRoot() - Self.gap) / 1.04 * 2
                side = max(0, min(full, clear))
                discCenter = CGPoint(x: w / 2, y: h / 2)
            }
        }
    }

    private var discRadius: CGFloat { side / 2 * 1.04 }

    var scaleControlMaxWidth: CGFloat {
        switch placement {
        case .below: return max(80, size.width - 32)
        case .beside:
            let free = size.width - safeArea.trailing - (discCenter.x + discRadius)
            return max(60, free - 16)
        case .corner: return 150
        }
    }

    var scaleControlCenter: CGPoint {
        let w = size.width, h = size.height
        switch placement {
        case .below:
            let bandTop = discCenter.y + side / 2
            let bandBottom = h - safeArea.bottom
            return CGPoint(x: w / 2, y: (bandTop + bandBottom) / 2)
        case .beside:
            // Centre in the visible margin between the disc and the safe edge.
            let discRight = discCenter.x + discRadius
            let rightEdge = w - safeArea.trailing
            return CGPoint(x: (discRight + rightEdge) / 2, y: h / 2)
        case .corner:
            return CGPoint(x: w - 12 - 75, y: h - safeArea.bottom - 12 - Self.controlHeight / 2)
        }
    }

    /// Rectangle outside the disc where the scale panel opens.
    var panelArea: CGRect {
        let w = size.width, h = size.height
        switch placement {
        case .below:
            let top = discCenter.y + discRadius + 4
            return CGRect(x: safeArea.leading, y: top,
                          width: max(0, w - safeArea.leading - safeArea.trailing),
                          height: max(0, h - safeArea.bottom - top))
        case .beside:
            let left = discCenter.x + discRadius + 4
            return CGRect(x: left, y: safeArea.top,
                          width: max(0, w - safeArea.trailing - left),
                          height: max(0, h - safeArea.top - safeArea.bottom))
        case .corner:
            let top = discCenter.y + discRadius + 4
            if h - safeArea.bottom - top >= 120 {
                return CGRect(x: safeArea.leading, y: top,
                              width: max(0, w - safeArea.leading - safeArea.trailing),
                              height: max(0, h - safeArea.bottom - top))
            }
            // Not enough room below: use the lower part of the screen as a
            // bottom sheet over the dimmed disc only when nothing else fits.
            return CGRect(x: safeArea.leading, y: h * 0.45,
                          width: max(0, w - safeArea.leading - safeArea.trailing),
                          height: h * 0.55 - safeArea.bottom)
        }
    }

    var panelAlignment: Alignment {
        placement == .beside ? .trailing : .bottom
    }

    var panelMaxWidth: CGFloat {
        placement == .beside ? max(120, panelArea.width - 16) : 520
    }

    var panelMaxHeight: CGFloat { max(80, panelArea.height - 16) }
}

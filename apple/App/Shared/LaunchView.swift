// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// First landing screen (docs/ux-step-through.md, step 1): a flowing X/Y
// oscilloscope trace rooted on the three-lobed curve r = cos 3θ, the
// approved lockup, and two clear choices: play instruments on this device
// or connect a device (Trillium Zero or another board over USB or
// Bluetooth). It stays until a choice is made; the choice is saved and can
// be changed anytime from Home or the phone instruments screen.
//
// The Rhodonea mark is never animated, rotated or redrawn (brand/BRAND.md
// section 2): the moving trace is a separate visual on the same curve, and
// the lockup image is shown as is. With Reduce Motion the trace is still.

import SwiftUI
import TrillKit
#if os(iOS)
import UIKit
#endif

/// How the app opens: phone instruments, or the device screens.
enum EntryChoice: String, CaseIterable {
    case phone
    case device

    static let defaultsKey = "entryChoice.v1"

    static var saved: EntryChoice {
        EntryChoice(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .device
    }

    func save() { UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey) }
}

/// "iPhone", "iPad" or "Mac", for button titles.
enum ThisDevice {
    static var name: String {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        return "Mac"
        #endif
    }
}

struct LaunchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var choose: (EntryChoice) -> Void
    @State private var shown = false

    var body: some View {
        ZStack {
            Rectangle().fill(Color.Trillium.black).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    Group {
                        if reduceMotion { LightTrails(progress: 1) } else { ScopeTrace() }
                    }
                    .frame(width: 250, height: 250)
                    .accessibilityHidden(true)
                    .padding(.top, 24)

                    VStack(spacing: 10) {
                        // Approved lockup (brand/wordmark/lockup-primary-transparent.svg).
                        Image("lockup-primary")
                            .resizable().scaledToFit().frame(width: 230)
                            .accessibilityLabel("Trillium")
                        Text("Play music with touch and motion")
                            .font(.callout)
                            .foregroundStyle(Color.Trillium.ash)
                    }
                    .opacity(shown ? 1 : 0)

                    VStack(spacing: 12) {
                        EntryButton(primary: true,
                                    title: "Play on \(ThisDevice.name)",
                                    subtitle: "Instruments ready to play. No setup.",
                                    symbol: "hand.tap") { choose(.phone) }
                            .accessibilityIdentifier("entry-phone")
                        EntryButton(primary: false,
                                    title: "Connect a Device",
                                    subtitle: "Trillium Zero or another board over USB or Bluetooth",
                                    symbol: "cable.connector") { choose(.device) }
                            .accessibilityIdentifier("entry-device")
                        Text("You can switch anytime.")
                            .font(.caption)
                            .foregroundStyle(Color.Trillium.ash)
                    }
                    .frame(maxWidth: 420)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown || reduceMotion ? 0 : 16)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            if reduceMotion { shown = true } else {
                withAnimation(.easeOut(duration: 0.9).delay(0.4)) { shown = true }
            }
        }
    }
}

/// One of the two big landing choices.
struct EntryButton: View {
    var primary: Bool
    var title: String
    var subtitle: String
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).opacity(0.8)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.callout.weight(.semibold)).opacity(0.7)
            }
            // Brand rule: black text on orange, never white.
            .foregroundStyle(primary ? Color.Trillium.black : Color.Trillium.warmWhite)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18)
                .fill(primary ? Color.Trillium.signal : Color.Trillium.graphite))
            .overlay(RoundedRectangle(cornerRadius: 18)
                .stroke(primary ? Color.clear : Color.Trillium.unavailable, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

/// A flowing X/Y oscilloscope trace on the three-lobed curve r = cos 3θ
/// (one petal up, as the mark). A bright beam runs around the curve with a
/// fading persistence trail and two softer echoes, while the curve itself
/// breathes slightly. Drawn at up to 60 frames per second.
struct ScopeTrace: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
            Canvas { ctx, size in
                Self.draw(in: &ctx, size: size, t: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    /// The curve at parameter th (radians), time t, radius R about c.
    static func point(_ th: Double, t: Double, R: Double, c: CGPoint) -> CGPoint {
        let breathe = 0.93 + 0.05 * sin(t * 0.8)
        let wobble = 0.045 * sin(5 * th + t * 1.1) + 0.025 * sin(2 * th - t * 0.7)
        let r = R * cos(3 * th) * (breathe + wobble)
        return CGPoint(x: c.x + r * sin(th), y: c.y - r * cos(th))
    }

    static func draw(in ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let R = Double(min(size.width, size.height)) / 2 * 0.92

        // Faint graticule ring and the whole curve, like a scope's persistence.
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)),
                   with: .color(Color.Trillium.ash.opacity(0.10)), lineWidth: 0.6)
        var whole = Path()
        let steps = 300
        for i in 0...steps {
            let p = point(Double(i) / Double(steps) * .pi, t: t, R: R, c: c)
            if i == 0 { whole.move(to: p) } else { whole.addLine(to: p) }
        }
        ctx.stroke(whole, with: .color(Color.Trillium.signal.opacity(0.16)), lineWidth: 1)

        // Beams: the main one and two echoes a third of the curve apart.
        let beams: [(offset: Double, strength: Double)] = [(0, 1), (Double.pi / 3, 0.35), (2 * Double.pi / 3, 0.2)]
        let head = t * 0.85
        for beam in beams {
            let h = head + beam.offset
            let segments = 70
            let span = 0.95
            ctx.drawLayer { glow in
                glow.addFilter(.blur(radius: 6))
                var path = Path()
                for k in 0...segments {
                    let p = point(h - Double(k) / Double(segments) * span * 0.5, t: t, R: R, c: c)
                    if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                glow.stroke(path, with: .color(Color.Trillium.amber.opacity(0.55 * beam.strength)),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
            }
            for k in 0..<segments {
                let a = Double(k) / Double(segments)
                let p0 = point(h - a * span, t: t, R: R, c: c)
                let p1 = point(h - (a + 1 / Double(segments)) * span, t: t, R: R, c: c)
                var seg = Path()
                seg.move(to: p0)
                seg.addLine(to: p1)
                let fade = pow(1 - a, 2) * beam.strength
                let colour = a < 0.3 ? Color.Trillium.amber : Color.Trillium.signal
                ctx.stroke(seg, with: .color(colour.opacity(fade)),
                           style: StrokeStyle(lineWidth: 2.4 - 1.4 * a, lineCap: .round))
            }
            if beam.strength == 1 {
                let p = point(h, t: t, R: R, c: c)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)),
                         with: .color(Color.Trillium.warmWhite))
            }
        }
        // The root: the curve's centre, where the three lobes meet.
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)),
                 with: .color(Color.Trillium.warmWhite.opacity(0.8)))
    }
}

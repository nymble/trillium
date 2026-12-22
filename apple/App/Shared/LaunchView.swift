// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// First landing screen (docs/ux-step-through.md, step 1), laid out like the
// trillium.music home page: the Light trails rose curve (brand/visuals,
// static after one short draw-in), the wordmark, "Music from motion." with
// "Musical instruments", and two pill choices: play instruments on this
// device, or connect a device (Trillium Zero or another board over USB or
// Bluetooth). It stays until a choice is made; the choice is saved and can
// be changed anytime from Home or the Instruments screen.
//
// The Rhodonea mark is never animated, rotated or redrawn (brand/BRAND.md
// section 2). With Reduce Motion the trails are shown complete at once.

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
    @State private var drawn: CGFloat = 0

    var body: some View {
        ZStack {
            LandingGround()
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)

                        // One 0.65 s draw-in, then still (no running beams).
                        LightTrails(progress: drawn)
                            .frame(width: trailsSide(geo.size), height: trailsSide(geo.size))
                            .accessibilityHidden(true)
                            .padding(.bottom, 24)

                        VStack(spacing: 0) {
                            // Outlined wordmark (brand/wordmark/trillium-wordmark-light300.svg).
                            Image("wordmark")
                                .renderingMode(.template)
                                .resizable().scaledToFit()
                                .frame(width: 150)
                                .foregroundStyle(Color.Trillium.warmWhite)
                                .accessibilityLabel("Trillium")
                                .padding(.bottom, 14)
                            Text("Music from motion.")
                                .font(.system(.title, design: .default).weight(.light))
                                .foregroundStyle(Color.Trillium.warmWhite)
                            Text("Musical instruments")
                                .font(.body)
                                .foregroundStyle(Color.Trillium.ashLight)
                                .padding(.top, 10)
                        }
                        .opacity(shown ? 1 : 0)

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) { choices }
                            VStack(spacing: 12) { choices }
                        }
                        .frame(maxWidth: 420)
                        .padding(.horizontal, 24)
                        .padding(.top, 28)
                        .opacity(shown ? 1 : 0)

                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
            }
        }
        .onAppear {
            if reduceMotion {
                drawn = 1
                shown = true
            } else {
                withAnimation(.easeOut(duration: 0.65)) { drawn = 1 }
                withAnimation(.easeOut(duration: 0.6).delay(0.3)) { shown = true }
            }
        }
    }

    @ViewBuilder private var choices: some View {
        EntryButton(primary: true, title: "Play on \(ThisDevice.name)") { choose(.phone) }
            .accessibilityIdentifier("entry-phone")
            .accessibilityHint("Instruments on this device")
        EntryButton(primary: false, title: "Connect a Device") { choose(.device) }
            .accessibilityIdentifier("entry-device")
            .accessibilityHint("Trillium Zero or another board over USB or Bluetooth")
    }

    /// About the site's hero size, smaller in landscape so the choices stay visible.
    private func trailsSide(_ size: CGSize) -> CGFloat {
        let landscape = size.width > size.height
        return min(landscape ? 200 : 300, size.width * 0.7, size.height * (landscape ? 0.42 : 0.4))
    }
}

/// The trillium.music hero ground: black with a soft lift behind the trails.
struct LandingGround: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.Trillium.black
                // Lift to about #18181B: graphite over black, fading out.
                RadialGradient(colors: [Color.Trillium.graphite.opacity(0.5), Color.Trillium.black.opacity(0)],
                               center: UnitPoint(x: 0.5, y: 0.42),
                               startRadius: 0,
                               endRadius: max(geo.size.width, geo.size.height) * 0.55)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// One of the two landing choices, as a pill like the site's buttons:
/// signal orange with black text, or an outlined pill.
struct EntryButton: View {
    var primary: Bool
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                // Brand rule: black text on orange, never white.
                .foregroundStyle(primary ? Color.Trillium.black : Color.Trillium.warmWhite)
                .padding(.horizontal, 24)
                .frame(minWidth: 170, minHeight: 48)
                .background(Capsule().fill(primary ? Color.Trillium.signal : Color.clear))
                .overlay(Capsule().stroke(primary ? Color.clear : Color.Trillium.ash, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

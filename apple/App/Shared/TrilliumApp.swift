// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
import SwiftUI

@main
struct TrilliumApp: App {
    @StateObject private var model = AppModel()
    #if os(iOS)
    @UIApplicationDelegateAdaptor(TrilliumAppDelegate.self) private var appDelegate
    #endif

    init() {
        #if os(iOS)
        // Icon states (brand/BRAND.md): resting tabs in ash light; the selected tab takes the signal tint.
        UITabBar.appearance().unselectedItemTintColor = UIColor(Color.Trillium.ashLight)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .trilliumStage()
        }
        #if os(macOS)
        .defaultSize(width: 980, height: 720)
        #endif
    }
}

enum AppTab: Hashable {
    case home, presets, sensors, settings
}

/// The landing screen first (LaunchView), then either the phone
/// instruments (PhoneHomeView) or the four device screens; everything
/// detailed lives under Settings.
struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var showLanding = ContentView.landingAtLaunch
    @State private var openHandpan = false
    @State private var openAnalysis = false
    @State private var openHex = false

    /// Tests and screenshots skip the landing with --skip-splash or --entry=.
    static var landingAtLaunch: Bool {
        let args = ProcessInfo.processInfo.arguments
        return !args.contains("--skip-splash") && !args.contains { $0.hasPrefix("--entry=") || $0.hasPrefix("--open=") }
    }

    var body: some View {
        ZStack {
            if model.entry == .phone {
                PhoneHomeView(openHandpan: $openHandpan, openAnalysis: $openAnalysis, openHex: $openHex)
                    .transition(.opacity)
            } else {
                TabView(selection: $model.tab) {
                    HomeView().tabItem { Label("Home", systemImage: "house") }.tag(AppTab.home)
                    PresetsView().tabItem { Label("Presets", image: "icon-presets") }.tag(AppTab.presets)
                    SensorsView().tabItem { Label("Sensors", image: "icon-live-monitor") }.tag(AppTab.sensors)
                    SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
                }
                .transition(.opacity)
            }
            if showLanding {
                LaunchView { choice in
                    model.entry = choice
                    withAnimation(.easeOut(duration: 0.35)) { showLanding = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.entry)
        .onAppear { applyLaunchOverrides() }
    }

    /// Simulator and screenshot helpers (--skip-splash, --entry=phone|device,
    /// --open=handpan|hex|analysis, --tab=home|presets|sensors|settings|instrument,
    /// --instrument-demo for synthetic motion in the instrument view).
    /// Ignored in normal launches; the iOS Simulator has no USB MIDI device.
    private func applyLaunchOverrides() {
        let args = ProcessInfo.processInfo.arguments
        if let arg = args.first(where: { $0.hasPrefix("--entry=") }),
           let e = EntryChoice(rawValue: String(arg.dropFirst("--entry=".count))) {
            model.entry = e
        }
        if args.contains("--open=handpan") {
            model.entry = .phone
            openHandpan = true
        }
        if args.contains("--open=hex") {
            model.entry = .phone
            openHex = true
        }
        if args.contains("--open=analysis") {
            model.entry = .phone
            openAnalysis = true
        }
        if args.contains("--open=tonnetz") || args.contains("--open=cube-dance") {
            model.entry = .phone
        }
        if let arg = args.first(where: { $0.hasPrefix("--tab=") }) {
            // Tabs are the device screens.
            if !args.contains(where: { $0.hasPrefix("--entry=") }) { model.entry = .device }
            switch String(arg.dropFirst("--tab=".count)) {
            case "home": model.tab = .home
            case "presets": model.tab = .presets
            case "sensors": model.tab = .sensors
            case "settings": model.tab = .settings
            case "instrument":
                model.tab = .presets
                model.showInstrument = true
            default: break
            }
        }
        if args.contains("--instrument-demo") { model.startInstrumentDemo() }
    }
}

/// The Light trails visual (brand/visuals): layered rose curves r = cos 3θ,
/// one petal up, signal-to-amber, drawn by `progress` (0…1). Layers follow
/// the kit's SVG: a soft glow, the main line, a fainter outer echo and a
/// slightly turned inner echo.
struct LightTrails: View {
    var progress: CGFloat
    /// #FF8A2A and #FFC247 from brand/visuals (the Light trails gradient); not brand tokens.
    static let midOrange = Color(red: 1.0, green: 0x8A / 255, blue: 0x2A / 255)
    static let endAmber = Color(red: 1.0, green: 0xC2 / 255, blue: 0x47 / 255)

    var body: some View {
        // Same three stops as the kit SVG and trillium.music (#FF5A1F, #FF8A2A, #FFC247).
        let gradient = LinearGradient(colors: [Color.Trillium.signal, LightTrails.midOrange, LightTrails.endAmber],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            RoseCurve(scale: 1).trim(from: 0, to: progress)
                .stroke(gradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .blur(radius: 6).opacity(0.6)
            RoseCurve(scale: 1.133).trim(from: 0, to: progress)
                .stroke(gradient, style: StrokeStyle(lineWidth: 0.8, lineCap: .round)).opacity(0.4)
            RoseCurve(scale: 0.907, turn: -3).trim(from: 0, to: progress)
                .stroke(gradient, style: StrokeStyle(lineWidth: 1.2, lineCap: .round)).opacity(0.65)
            RoseCurve(scale: 1).trim(from: 0, to: progress)
                .stroke(gradient, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            Circle().fill(Color.Trillium.warmWhite).frame(width: 5, height: 5).opacity(Double(progress))
        }
    }
}

/// Rose curve r = cos 3θ (three petals, one pointing up) in one stroke.
struct RoseCurve: Shape {
    var scale: CGFloat = 1
    /// Extra turn in degrees (the kit's inner echo is turned slightly).
    var turn: Double = 0

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        // Fit the largest echo (1.133 × the main curve) inside the frame.
        let R = min(rect.width, rect.height) / 2 / 1.133 * scale
        var p = Path()
        let steps = 240
        for i in 0...steps {
            let th = Double(i) / Double(steps) * .pi
            let r = R * CGFloat(cos(3 * th))
            let a = th + turn * .pi / 180
            let pt = CGPoint(x: c.x + r * CGFloat(sin(a)), y: c.y - r * CGFloat(cos(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Instruments screen (docs/ux-step-through.md, step 2): a grid of the
// instruments this device plays by itself (PhoneInstrumentCatalog), each
// tile opening its instrument full screen. "Connect a Device" and Settings
// are toolbar buttons, so the grid stays the focus.

import SwiftUI
import TrillKit

struct PhoneHomeView: View {
    @EnvironmentObject var model: AppModel
    @Binding var openHandpan: Bool
    @Binding var openAnalysis: Bool
    @State private var openHex = false
    @State private var openTonnetz = false
    @State private var openCubeDance = false
    #if os(iOS)
    @State private var openMotion = false
    #endif
    @State private var handpanSettings = PhoneHandpanSettings.load()
    @State private var hexSettings = HexSettings.load()
    @State private var showSettings = false
    @State private var didApplyHarmonyLaunchOverride = false

    /// Two columns on an iPhone in portrait; more as the width allows
    /// (landscape, iPad, Mac), sized for a dozen or more instruments.
    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(PhoneInstrument.available) { instrument in
                        tile(instrument)
                    }
                }
                .padding(16)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .trilliumGround()
            .navigationTitle("Instruments")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { model.entry = .device } label: {
                        Label("Connect a Device", systemImage: "cable.connector")
                    }
                    .accessibilityIdentifier("switch-to-device")
                    Button { showSettings = true } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("open-settings")
                }
            }
            .navigationDestination(for: SettingsPage.self) { page in
                if page == .output { OutputView() } else { EmptyView() }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(model)
                .trilliumStage()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showSettings = false }
                    }
                }
                #if os(macOS)
                .frame(minWidth: 640, minHeight: 560)
                #endif
        }
        .onAppear {
            handpanSettings = PhoneHandpanSettings.load()
            hexSettings = HexSettings.load()
        }
        .task {
            guard !didApplyHarmonyLaunchOverride else { return }
            didApplyHarmonyLaunchOverride = true
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--open=tonnetz") { openTonnetz = true }
            if args.contains("--open=cube-dance") { openCubeDance = true }
        }
        .onChange(of: openHandpan) { open in
            if !open { handpanSettings = PhoneHandpanSettings.load() }
        }
        .onChange(of: openHex) { open in
            if !open { hexSettings = HexSettings.load() }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $openHandpan) {
            PhoneHandpanView().environmentObject(model).trilliumStage()
        }
        .fullScreenCover(isPresented: $openHex) {
            PhoneHexView().environmentObject(model).trilliumStage()
        }
        .fullScreenCover(isPresented: $openTonnetz) {
            PhoneTonnetzView().environmentObject(model).trilliumStage()
        }
        .fullScreenCover(isPresented: $openCubeDance) {
            PhoneCubeDanceView().environmentObject(model).trilliumStage()
        }
        .fullScreenCover(isPresented: $openMotion) {
            PhoneSensorsView().environmentObject(model).trilliumStage()
        }
        .fullScreenCover(isPresented: $openAnalysis) {
            AnalysisView().environmentObject(model).trilliumStage()
        }
        #else
        .sheet(isPresented: $openHandpan) {
            PhoneHandpanView().environmentObject(model).trilliumStage()
                .frame(minWidth: 560, idealWidth: 640, minHeight: 680, idealHeight: 760)
        }
        .sheet(isPresented: $openHex) {
            PhoneHexView().environmentObject(model).trilliumStage()
                .frame(minWidth: 720, idealWidth: 840, minHeight: 420, idealHeight: 480)
        }
        .sheet(isPresented: $openTonnetz) {
            PhoneTonnetzView().environmentObject(model).trilliumStage()
                .frame(minWidth: 720, idealWidth: 880, minHeight: 520, idealHeight: 620)
        }
        .sheet(isPresented: $openCubeDance) {
            PhoneCubeDanceView().environmentObject(model).trilliumStage()
                .frame(minWidth: 680, idealWidth: 800, minHeight: 640, idealHeight: 740)
        }
        .sheet(isPresented: $openAnalysis) {
            AnalysisView().environmentObject(model).trilliumStage()
                .frame(minWidth: 920, idealWidth: 1040, minHeight: 620, idealHeight: 720)
        }
        #endif
    }

    @ViewBuilder private func tile(_ instrument: PhoneInstrument) -> some View {
        switch instrument {
        case .handpan:
            Button { openHandpan = true } label: {
                InstrumentTile(instrument: .handpan, subtitle: handpanSettings.title) {
                    HandpanThumbnail(settings: handpanSettings)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Handpan, \(handpanSettings.title)")
            .accessibilityIdentifier("open-handpan")
        case .hex:
            let center = HexLayout(transpose: hexSettings.transpose).centerNoteName
            Button { openHex = true } label: {
                InstrumentTile(instrument: .hex, subtitle: "Compact 3-4-7 · \(center)") {
                    HexThumbnail()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hex 3-4-7, Compact 3-4-7 centered on \(center)")
            .accessibilityIdentifier("open-hex")
        case .tonnetz:
            Button { openTonnetz = true } label: {
                InstrumentTile(instrument: .tonnetz, subtitle: instrument.subtitle) {
                    TonnetzThumbnail()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tonnetz, \(instrument.subtitle)")
            .accessibilityIdentifier("open-tonnetz")
        case .cubeDance:
            Button { openCubeDance = true } label: {
                InstrumentTile(instrument: .cubeDance, subtitle: instrument.subtitle) {
                    CubeDanceThumbnail()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cube Dance, \(instrument.subtitle)")
            .accessibilityIdentifier("open-cubedance")
        #if os(iOS)
        case .motion:
            Button { openMotion = true } label: {
                InstrumentTile(instrument: .motion, subtitle: instrument.subtitle) {
                    SymbolThumbnail(symbol: "gyroscope")
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Motion, \(instrument.subtitle)")
            .accessibilityIdentifier("open-motion")
        #endif
        case .analysis:
            Button { openAnalysis = true } label: {
                InstrumentTile(instrument: .analysis, subtitle: instrument.subtitle) {
                    AnalysisThumbnail()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Analysis, \(instrument.subtitle)")
            .accessibilityIdentifier("open-analysis")
        }
    }
}

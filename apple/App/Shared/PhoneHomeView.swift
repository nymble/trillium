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
    @State private var handpanSettings = PhoneHandpanSettings.load()
    @State private var showSettings = false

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
        .onAppear { handpanSettings = PhoneHandpanSettings.load() }
        .onChange(of: openHandpan) { open in
            if !open { handpanSettings = PhoneHandpanSettings.load() }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $openHandpan) {
            PhoneHandpanView().environmentObject(model).trilliumStage()
        }
        #else
        .sheet(isPresented: $openHandpan) {
            PhoneHandpanView().environmentObject(model).trilliumStage()
                .frame(minWidth: 560, idealWidth: 640, minHeight: 680, idealHeight: 760)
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
        #if os(iOS)
        case .motion:
            NavigationLink {
                PhoneSensorsView()
            } label: {
                InstrumentTile(instrument: .motion, subtitle: instrument.subtitle) {
                    SymbolThumbnail(symbol: "gyroscope")
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("open-motion")
        #endif
        }
    }
}

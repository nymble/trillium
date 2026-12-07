// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Settings › Output: the instrument router (docs/instrument-router.md).
// For each source (board gestures, app-generated MIDI, phone sensors) pick
// where it plays, and optionally keep only some channels and message types.
// The default configuration is what the app always did.

import SwiftUI
import TrillKit

struct OutputView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Bell on this device") {
                    Text(model.localVoiceRunning ? "Ready" : model.localVoiceNeeded ? "Starting…" : "Off")
                        .foregroundStyle(.secondary)
                }
                if model.localVoiceNeeded, let e = model.localVoiceError {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
                Button("Play a test note") { model.playLocalVoiceTest() }
                    .disabled(!model.localVoiceRunning)
            } header: {
                Text("This device")
            } footer: {
                Text("A struck-bell instrument played by Trillium itself, one note at a time like the board's Bell. It runs only while a route below sends to it.")
            }

            ForEach(RouteSource.allCases, id: \.self) { source in
                Section {
                    ForEach(RouteDestination.allCases, id: \.self) { dest in
                        RouteRow(route: model.routerConfig.route(source, dest)) { model.updateRoute($0) }
                    }
                } header: {
                    Text(source.title)
                } footer: {
                    Text(Self.footer(source))
                }
            }

            Section {
                Button("Restore default routes") { confirmReset = true }
            } footer: {
                Text("Default: app-generated MIDI goes to \(RouteDestination.appSource.title) unchanged, the phone sensors play on this device, and nothing else is routed.")
            }
        }
        .formStyle(.grouped)
        .trilliumGround()
        .navigationTitle("Output")
        .confirmationDialog("Restore the default routes?", isPresented: $confirmReset) {
            Button("Restore default routes", role: .destructive) { model.resetRouter() }
        }
    }

    static func footer(_ s: RouteSource) -> String {
        switch s {
        case .board:
            return "MIDI the board plays itself (its instrument port, the one the MIDI monitor follows), over USB or Bluetooth. Music apps that listen to the board directly still get it unchanged."
        case .appGenerated:
            return "Notes from the instrument view, while App-generated MIDI is on. \(RouteDestination.appSource.title) is the source music apps listen to, with its direct sends."
        case .phoneSensors:
            return "The experimental Phone sensors screen, only while it is open. \(RouteDestination.appSource.title) needs App-generated MIDI on."
        }
    }
}

/// One source → destination route: on or off, and what it keeps.
struct RouteRow: View {
    let route: InstrumentRoute
    let change: (InstrumentRoute) -> Void

    var body: some View {
        if !route.destination.isAvailable {
            LabeledContent(route.destination.title) {
                Text("Coming later").foregroundStyle(.secondary)
            }
        } else {
            Toggle(route.destination.title, isOn: binding(\.enabled))
            if route.enabled {
                DisclosureGroup(route.passAll ? "Passes everything" : summary) {
                    Toggle("Pass everything", isOn: binding(\.passAll))
                    if !route.passAll {
                        Picker("Channel", selection: channelBinding) {
                            Text("All").tag(-1)
                            ForEach(0..<16, id: \.self) { Text("\($0 + 1)").tag($0) }
                        }
                        ForEach(0..<MessageKinds.named.count, id: \.self) { i in
                            Toggle(MessageKinds.named[i].1, isOn: kindBinding(MessageKinds.named[i].0))
                        }
                    }
                }
                .font(.callout)
            }
        }
    }

    private var summary: String {
        let ch = route.channels == InstrumentRoute.allChannels ? "all channels"
            : (0..<16).filter { route.channels & (1 << UInt16($0)) != 0 }.map { "channel \($0 + 1)" }.joined(separator: ", ")
        let kinds = MessageKinds.named.filter { route.kinds.contains($0.0) }.map(\.1)
        return "Keeps " + (kinds.isEmpty ? "nothing" : kinds.joined(separator: ", ").lowercased()) + " on " + (ch.isEmpty ? "no channel" : ch)
    }

    private func binding(_ key: WritableKeyPath<InstrumentRoute, Bool>) -> Binding<Bool> {
        Binding(get: { route[keyPath: key] }, set: { var r = route; r[keyPath: key] = $0; change(r) })
    }

    private var channelBinding: Binding<Int> {
        Binding(get: {
            guard route.channels != InstrumentRoute.allChannels, route.channels.nonzeroBitCount == 1 else { return -1 }
            return route.channels.trailingZeroBitCount
        }, set: { ch in
            var r = route
            r.channels = ch < 0 ? InstrumentRoute.allChannels : UInt16(1) << UInt16(ch)
            change(r)
        })
    }

    private func kindBinding(_ k: MessageKinds) -> Binding<Bool> {
        Binding(get: { route.kinds.contains(k) }, set: { on in
            var r = route
            if on { r.kinds.insert(k) } else { r.kinds.remove(k) }
            change(r)
        })
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Phone mode home (docs/ux-step-through.md, step 2): the instruments this
// device plays by itself, led by Handpan. Opening an instrument fills the
// screen (PhoneHandpanView). "Connect a Device" switches to the device
// screens at any time.

import SwiftUI
import TrillKit

struct PhoneHomeView: View {
    @EnvironmentObject var model: AppModel
    @Binding var openHandpan: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 14) {
                        TrilliumMark(size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Instruments").font(.title.weight(.semibold))
                            Text("Play with touch and motion. No device needed.")
                                .foregroundStyle(.secondary)
                        }
                    }

                    HandpanFeatureCard { openHandpan = true }

                    #if os(iOS)
                    NavigationLink {
                        PhoneSensorsView()
                    } label: {
                        InstrumentRow(title: "Motion", symbol: "gyroscope",
                                      detail: "Roll to choose a note, shake or tap the phone to play. Experimental.")
                    }
                    .buttonStyle(.plain)
                    #endif

                    InstrumentRow(title: "More instruments", symbol: "sparkles",
                                  detail: "Generative and ensemble instruments are on the way.")
                        .opacity(0.6)

                    Card {
                        Label("Have a Trillium Zero or another board?", systemImage: "cable.connector")
                            .font(.headline)
                        Text("Connect it over USB or Bluetooth to play with its sensors.")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("Connect a Device") { model.entry = .device }
                            .buttonStyle(.trilliumSecondary)
                            .accessibilityIdentifier("switch-to-device")
                    }
                }
                .padding()
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .trilliumGround()
            .navigationTitle("Play")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: SettingsPage.self) { page in
                if page == .output { OutputView() } else { EmptyView() }
            }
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
}

/// The featured Handpan card: a small disc and one Play button.
struct HandpanFeatureCard: View {
    var play: () -> Void
    @State private var settings = PhoneHandpanSettings.load()

    var body: some View {
        Button(action: play) {
            HStack(spacing: 16) {
                HandpanDisc(handpan: PhoneHandpan(settings: settings), strikes: [], date: Date(),
                            labels: false, reduceMotion: true)
                    .frame(width: 112, height: 112)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Handpan").font(.title2.weight(.semibold))
                    Text("Tap the ding and tone fields. Tilt to shape the tone, chords and rolls welcome.")
                        .font(.callout).foregroundStyle(Color.Trillium.ashLight)
                        .multilineTextAlignment(.leading)
                    Text(settings.title).font(.caption.weight(.semibold)).foregroundStyle(Color.Trillium.amber)
                    Text("Play")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.Trillium.black)
                        .padding(.horizontal, 18).padding(.vertical, 7)
                        .background(Capsule().fill(Color.Trillium.signal))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color.Trillium.graphite))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.Trillium.signal.opacity(0.35), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play Handpan, \(settings.title)")
        .accessibilityIdentifier("open-handpan")
        .onAppear { settings = PhoneHandpanSettings.load() }
    }
}

struct InstrumentRow: View {
    var title: String
    var symbol: String
    var detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).frame(width: 32).foregroundStyle(Color.Trillium.signal)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.Trillium.graphite))
        .contentShape(Rectangle())
    }
}

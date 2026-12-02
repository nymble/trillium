// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Bell screen: the one playable instrument (firmware mode 4). One big note
// name, the five zone tiles with a roll needle, a strike meter and two
// controls (Key, Set level). The board plays with this screen closed too;
// it is only a guide. Orange is for the selected note and the live strike,
// amber for the last strike. See docs/midi-mapping.md.

import SwiftUI
import TrillKit

struct BellView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let cfg = model.bellConfig
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                statusLine
                if !model.bellActive || model.bellNeedsFirmware { setupCard }
                // Live part: observes only BellDisplay, which changes when
                // what is drawn changes (not once per telemetry frame).
                BellLive(display: model.bellDisplay, notes: Bell.notes(cfg), threshold: threshold(cfg))
                controls(cfg)
                Text("Roll to choose, strike or tap to play, harder for louder. Turn face down to mute.")
                    .font(.callout).foregroundStyle(.secondary)
                if model.bellActive, model.instrumentMIDIOn {
                    Text("App-generated MIDI (instrument view) sends no notes while Bell plays, so each strike is one note.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                BellCounters(display: model.bellDisplay)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding()
        }
        .trilliumGround()
        .navigationTitle("Bell")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear { model.bellVisible = true }
        .onDisappear { model.bellVisible = false }
    }

    private func threshold(_ cfg: DeviceConfig) -> Double {
        let thr = Double(cfg[.tapThresholdCg]) / 100
        return thr / (thr + Bell.fullG)
    }

    @ViewBuilder private var statusLine: some View {
        HStack {
            Text("Bell · \(ScaleKind(rawValue: model.bellConfig[.scale])?.name ?? "Pentatonic") from \(NoteName.name(UInt8(model.bellConfig[.baseNote])))")
            Spacer()
            if model.session.isReady {
                Label(model.bellActive ? "Playing on Trillium" : "Connected", systemImage: "checkmark.circle")
                    .foregroundStyle(Color.Trillium.connected)
            } else {
                Label("Not connected", systemImage: "cable.connector.slash").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }

    @ViewBuilder private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.bellNeedsFirmware {
                Text("This board's firmware doesn't have Bell yet.").font(.headline)
                Text("Install the firmware that comes with this app (Settings › Firmware), then choose Bell again. Your other configurations keep working.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Open Firmware") { model.openFirmware() }.buttonStyle(.trilliumPrimary)
            } else {
                Text("Bell isn't the current configuration.").font(.headline)
                Text(model.session.isReady ? "Use Bell to send it to Trillium. The board plays it, with or without this screen."
                     : "Connect on the Home tab, then use Bell.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Use Bell") { model.useBell() }.buttonStyle(.trilliumPrimary)
                    .disabled(!model.session.isReady)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))
    }

    private func controls(_ cfg: DeviceConfig) -> some View {
        HStack(spacing: 12) {
            Picker("Key", selection: Binding(get: { cfg[.baseNote] }, set: { model.setBellKey($0) })) {
                ForEach(Bell.keys, id: \.self) { k in Text("Key: \(NoteName.name(UInt8(k)))").tag(k) }
            }
            .pickerStyle(.menu)
            .disabled(!model.bellActive || !model.session.isReady)
            Button("Set level") { model.setBellLevel() }
                .buttonStyle(.trilliumSecondary)
                .disabled(!model.session.isReady)
                .help("Hold Trillium the way you play it; this pose becomes the middle note.")
            Spacer()
        }
    }
}

/// Note name, zones and meter: the only part that follows the board.
struct BellLive: View {
    @ObservedObject var display: BellDisplay
    let notes: [Int]
    let threshold: Double

    var body: some View {
        let st = display.state
        VStack(alignment: .leading, spacing: 18) {
            bigNote(st)
            BellZones(notes: notes, zone: st.zone, roll: st.roll.map { Double($0) }, muted: st.muted)
                .frame(height: 96)
            BellMeter(push: Double(st.push) / Double(BellFollower.pushSteps), threshold: threshold, score: display.score)
        }
    }

    private func bigNote(_ st: BellDisplayState) -> some View {
        let note = st.zone.map { notes[$0] }
        let name = note.map { NoteName.name(UInt8($0)) } ?? "–"
        let letter = String(name.prefix { !$0.isNumber })
        return VStack(spacing: 2) {
            Text(st.muted ? "Muted" : letter)
                .font(.system(size: st.muted ? 56 : 120, weight: .semibold, design: .rounded))
                .foregroundStyle(st.muted ? Color.Trillium.ash : Color.Trillium.warmWhite)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(st.muted ? "Muted" : "Selected note \(name)")
            Text(st.roll.map { "\(name) · roll \($0)°" } ?? "No motion data yet")
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Optional counters for the 10-minute test.
struct BellCounters: View {
    @ObservedObject var display: BellDisplay
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Test counters", isExpanded: $expanded) {
            let s = display.score
            let bands = s.velocities.reduce(into: [0, 0, 0]) { $0[Bell.band(velocity: $1)] += 1 }
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Strikes", value: "\(s.strikes)")
                LabeledContent("Close doubles (under \(Int(BellScore.doubleWindow * 1000)) ms)", value: "\(s.doubles)")
                LabeledContent("Soft / medium / hard", value: "\(bands[0]) / \(bands[1]) / \(bands[2])")
                Button("Reset counters") { display.score.reset() }.controlSize(.small)
            }
            .font(.callout)
            .padding(.top, 6)
        }
    }
}

/// The five notes as tiles with the zone edges, the 3° hold bands and a
/// needle at the current roll (−42°…+42° across).
struct BellZones: View {
    let notes: [Int]
    let zone: Int?
    let roll: Double?
    let muted: Bool

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let span = 42.0
            let x: (Double) -> CGFloat = { deg in CGFloat((max(-span, min(span, deg)) + span) / (2 * span)) * w }
            ZStack(alignment: .topLeading) {
                ForEach(0..<Bell.zones, id: \.self) { z in
                    let e = Bell.edges(z)
                    let lo = x(e.lower.isFinite ? e.lower : -span)
                    let hi = x(e.upper.isFinite ? e.upper : span)
                    let selected = z == zone && !muted
                    RoundedRectangle(cornerRadius: 10)
                        .fill(selected ? Color.Trillium.signal : Color.Trillium.graphite)
                        .overlay(Text(NoteName.name(UInt8(notes[z]))).font(.title3.weight(.semibold))
                            .foregroundStyle(selected ? Color.Trillium.black : Color.Trillium.warmWhite))
                        .frame(width: max(0, hi - lo - 4), height: 64)
                        .offset(x: lo + 2, y: 0)
                }
                ForEach(1..<Bell.zones, id: \.self) { z in
                    let edge = Bell.edges(z).lower
                    Rectangle().fill(Color.Trillium.amber.opacity(0.25))
                        .frame(width: x(edge + Bell.hysteresisDeg) - x(edge - Bell.hysteresisDeg), height: 70)
                        .offset(x: x(edge - Bell.hysteresisDeg), y: -3)
                        .allowsHitTesting(false)
                }
                if let r = roll {
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.warmWhite)
                        .offset(x: x(r) - 6, y: 72)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Note zones")
    }
}

/// Live push against the threshold, and the last strike the board played.
struct BellMeter: View {
    let push: Double
    let threshold: Double
    let score: BellScore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Strike").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if let v = score.lastVelocity, let n = score.lastNote {
                    Text("Last \(v) · \(NoteName.name(UInt8(n)))").font(.callout.monospacedDigit())
                        .foregroundStyle(Color.Trillium.amber)
                }
            }
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.Trillium.graphite)
                    if let v = score.lastVelocity {
                        Capsule().fill(Color.Trillium.amber.opacity(0.5)).frame(width: w * Double(v) / 127)
                    }
                    Capsule().fill(Color.Trillium.signal).frame(width: w * push)
                    Rectangle().fill(Color.Trillium.warmWhite).frame(width: 1.5, height: 24).offset(x: w * threshold)
                }
            }
            .frame(height: 18)
            Text("The line is the strike threshold. Amber is the velocity of the last note Trillium played.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Entry on the Presets screen.
struct BellEntryCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Bell instrument").font(.headline)
                Text("One playable instrument: roll to choose one of five notes, strike to play it. The board plays it with any MIDI app; this screen shows where you are.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Open Bell") { model.showBell = true }
                .buttonStyle(.trilliumPrimary)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.Trillium.graphite))
    }
}

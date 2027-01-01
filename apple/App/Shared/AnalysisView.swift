// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Real-time audio Analysis screen for iPhone, iPad, and macOS.
// Modes: Note, Chord, Key, and Overview. Powered by trillium-dsp (MIT).

import SwiftUI
import TrillKit

enum AnalysisMode: String, CaseIterable, Identifiable {
    case note = "Note"
    case chord = "Chord"
    case key = "Key"
    case overview = "Overview"

    var id: String { rawValue }
}

struct AnalysisView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var session = AnalysisSession()
    @State private var mode: AnalysisMode = .overview

    private let a4Choices: [Float] = [432, 440, 442, 444]

    private var isWide: Bool {
        #if os(macOS)
        return true
        #else
        return sizeClass == .regular
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            modeBar
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

            if let err = session.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.Trillium.amber)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.warmWhite)
                    Spacer()
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.Trillium.graphite))
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }

            ScrollView {
                Group {
                    switch mode {
                    case .overview:
                        overviewLayout
                    case .note:
                        noteFocusedLayout
                    case .chord:
                        chordFocusedLayout
                    case .key:
                        keyFocusedLayout
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: 1120)
                .frame(maxWidth: .infinity)
            }
        }
        .trilliumGround()
        .onAppear {
            InstrumentTeardown.noteOpened("analysis")
            session.start()
        }
        .onDisappear {
            // Let the dismissal finish first; see InstrumentTeardown.
            InstrumentTeardown.afterDismissal("analysis") { session.stop() }
        }
    }

    // MARK: - Header & Mode Bar

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 8) {
                    TrilliumMark(size: 18)
                    Text("Trillium Sense")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.Trillium.ashLight)
                }
                Spacer()
                Button {
                    session.resetHistory()
                } label: {
                    Text("Reset")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.Trillium.ashLight)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 10)

                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                        Text("Instruments")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(Color.Trillium.ashLight)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("close-analysis")
            }

            HStack(alignment: .center, spacing: 10) {
                Text("Analysis")
                    .font(.system(size: isWide ? 30 : 26, weight: .bold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                Spacer()
                if isWide {
                    statusPills
                }
            }

            if !isWide {
                statusPills
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    private var statusPills: some View {
        HStack(spacing: 8) {
            // Input source pill
            HStack(spacing: 6) {
                Circle()
                    .fill(session.isLive ? Color.Trillium.connected : Color.Trillium.ash)
                    .frame(width: 7, height: 7)
                Text(session.inputName)
                    .lineLimit(1)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.Trillium.warmWhite)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.Trillium.graphite))

            // A4 calibration menu
            Menu {
                ForEach(a4Choices, id: \.self) { hz in
                    Button("A4 = \(Int(hz)) Hz") {
                        session.a4Hz = hz
                    }
                }
            } label: {
                Text("A4 = \(Int(session.a4Hz)) Hz")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.Trillium.graphite))
            }
            .menuStyle(.borderlessButton)

            // Live / Pause toggle pill
            Button {
                session.toggleLive()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(session.isLive ? Color.Trillium.connected : Color.Trillium.amber)
                        .frame(width: 7, height: 7)
                    Text(session.statusLabel)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.Trillium.warmWhite)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.Trillium.graphite))
                .overlay(Capsule().stroke(session.isLive ? Color.Trillium.connected.opacity(0.4) : Color.Trillium.unavailable, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("toggle-analysis-live")
        }
    }

    private var modeBar: some View {
        HStack(spacing: 4) {
            ForEach(AnalysisMode.allCases) { m in
                let active = (mode == m)
                Button {
                    mode = m
                } label: {
                    Text(m.rawValue)
                        .font(.subheadline.weight(active ? .semibold : .medium))
                        .foregroundStyle(active ? Color.Trillium.black : Color.Trillium.ashLight)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(active ? Color.Trillium.signal : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("analysis-mode-\(m.rawValue.lowercased())")
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.Trillium.graphite))
    }

    // MARK: - Layouts

    @ViewBuilder
    private var overviewLayout: some View {
        if isWide {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    noteCard.frame(maxWidth: .infinity)
                    chordCard.frame(maxWidth: .infinity)
                    keyCard.frame(maxWidth: .infinity)
                    outputsCard.frame(maxWidth: .infinity)
                }
                chromaCard
                HStack(alignment: .top, spacing: 12) {
                    historyCard.frame(maxWidth: .infinity)
                    traceAndLevelCard.frame(width: 320)
                }
            }
        } else {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 12) {
                        noteCard
                        traceAndLevelCard
                    }
                    VStack(spacing: 12) {
                        chordCard
                        keyCard
                    }
                }
                chromaCard
                historyCard
                outputsCard
            }
        }
    }

    private var noteFocusedLayout: some View {
        VStack(spacing: 12) {
            noteCard(large: true)
            traceAndLevelCard
            outputsCard
        }
    }

    private var chordFocusedLayout: some View {
        VStack(spacing: 12) {
            chordCard(large: true)
            chromaCard
            historyCard
            outputsCard
        }
    }

    private var keyFocusedLayout: some View {
        VStack(spacing: 12) {
            keyCard(large: true)
            chromaCard
            historyCard
        }
    }

    // MARK: - Cards

    private var noteCard: some View { noteCard(large: false) }

    private func noteCard(large: Bool) -> some View {
        let s = session.snapshot
        let centsText: String = {
            guard s.pitchDetected else { return "-- ¢" }
            let rounded = Int(s.cents.rounded())
            return rounded >= 0 ? "+\(rounded) ¢" : "\(rounded) ¢"
        }()
        let freqText = s.pitchDetected ? String(format: "%.1f Hz", s.frequencyHz) : "-- Hz"
        let normPos = s.pitchDetected ? CGFloat((max(-50, min(50, s.cents)) + 50) / 100.0) : 0.5

        return cardContainer {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    cardTitle("NOTE")
                    Spacer()
                    Text(freqText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.Trillium.ashLight)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(s.noteLabel)
                        .font(.system(size: large ? 72 : 44, weight: .bold))
                        .foregroundStyle(Color.Trillium.warmWhite)
                    Spacer()
                    Text(centsText)
                        .font(.system(size: large ? 20 : 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(abs(s.cents) < 6 && s.pitchDetected ? Color.Trillium.connected : Color.Trillium.amber)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.Trillium.black)
                            .frame(height: 6)
                        Rectangle()
                            .fill(Color.Trillium.ash)
                            .frame(width: 1.5, height: 14)
                            .position(x: geo.size.width * 0.5, y: 7)
                        if s.pitchDetected {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(abs(s.cents) < 6 ? Color.Trillium.connected : Color.Trillium.amber)
                                .frame(width: 4, height: 16)
                                .position(x: geo.size.width * normPos, y: 7)
                        }
                    }
                }
                .frame(height: 16)

                HStack {
                    Text("-50 ¢")
                    Spacer()
                    Text("in tune")
                    Spacer()
                    Text("+50 ¢")
                }
                .font(.caption2)
                .foregroundStyle(Color.Trillium.ash)
            }
        }
    }

    private var chordCard: some View { chordCard(large: false) }

    private func chordCard(large: Bool) -> some View {
        let s = session.snapshot
        let holdSec = String(format: "held %.1f s", Double(s.chordHoldMs) / 1000.0)
        let alts = s.chordAlternates.isEmpty ? "Listening..." : "Also possible: " + s.chordAlternates.joined(separator: ", ")

        return cardContainer {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    cardTitle("CHORD")
                    Spacer()
                    if s.chordDetected {
                        Text(holdSec)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.Trillium.ashLight)
                    }
                }

                Text(s.chordLabel)
                    .font(.system(size: large ? 64 : 40, weight: .bold))
                    .foregroundStyle(Color.Trillium.warmWhite)

                confidenceBar(value: s.chordDetected ? CGFloat(s.chordConfidence) : 0)

                Text(alts)
                    .font(.caption)
                    .foregroundStyle(Color.Trillium.ashLight)
                    .lineLimit(1)
            }
        }
    }

    private var keyCard: some View { keyCard(large: false) }

    private func keyCard(large: Bool) -> some View {
        let s = session.snapshot
        let alts = s.keyAlternates.isEmpty ? "Accumulating harmony..." : "Also possible: " + s.keyAlternates.joined(separator: ", ")

        return cardContainer {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    cardTitle("KEY")
                    Spacer()
                    Text(s.camelotCode)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.Trillium.ashLight)
                }

                Text(s.keyLabel)
                    .font(.system(size: large ? 48 : 30, weight: .bold))
                    .foregroundStyle(Color.Trillium.warmWhite)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                confidenceBar(value: s.keyDetected ? CGFloat(s.keyConfidence) : 0)

                Text(alts)
                    .font(.caption)
                    .foregroundStyle(Color.Trillium.ashLight)
                    .lineLimit(1)
            }
        }
    }

    private var outputsCard: some View {
        cardContainer {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    cardTitle("OUTPUTS")
                    Spacer()
                    Text("Trillium Analysis")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.Trillium.ashLight)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.Trillium.ash.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        )
                }

                Toggle(isOn: $session.midiNotesEnabled) {
                    Text("MIDI out · notes")
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.warmWhite)
                }
                .tint(Color.Trillium.signal)

                Toggle(isOn: $session.midiChordsEnabled) {
                    Text("MIDI out · chords")
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.warmWhite)
                }
                .tint(Color.Trillium.signal)

                HStack {
                    Text("Channel")
                        .foregroundStyle(Color.Trillium.ashLight)
                    Spacer()
                    Text("1 · notes   2 · chords")
                        .foregroundStyle(Color.Trillium.ashLight)
                }
                .font(.caption2)

                HStack {
                    Text("Pitch correction")
                        .foregroundStyle(Color.Trillium.ash)
                    Spacer()
                    Text("Planned")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.Trillium.ash)
                }
                .font(.caption)

                HStack {
                    Text("Trillium Base")
                        .foregroundStyle(Color.Trillium.ash)
                    Spacer()
                    Text("Planned")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.Trillium.ash)
                }
                .font(.caption)
            }
        }
    }

    private var chromaCard: some View {
        let s = session.snapshot
        return cardContainer {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    cardTitle("CHROMA")
                    Spacer()
                    Text(isWide ? "12 pitch classes · chord tones highlighted" : "12 pitch classes")
                        .font(.caption2)
                        .foregroundStyle(Color.Trillium.ashLight)
                }

                HStack(alignment: .bottom, spacing: isWide ? 10 : 6) {
                    ForEach(0..<12, id: \.self) { pc in
                        let val = pc < s.chroma.count ? CGFloat(max(0.06, min(1.0, s.chroma[pc]))) : 0.06
                        let isRoot = s.chordDetected && Int(s.chordRoot) == pc
                        let isChordTone = s.chordDetected && ((s.chordToneMask & (1 << pc)) != 0)
                        let barColor: Color = isRoot
                            ? Color.Trillium.signal
                            : (isChordTone ? Color.Trillium.amber : Color.Trillium.unavailable)

                        VStack(spacing: 5) {
                            GeometryReader { geo in
                                VStack {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(barColor)
                                        .frame(height: max(6, geo.size.height * val))
                                }
                            }
                            .frame(height: isWide ? 105 : 74)

                            Text(MusicPitchClass.names[pc])
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(isRoot || isChordTone ? Color.Trillium.warmWhite : Color.Trillium.ashLight)
                        }
                    }
                }
            }
        }
    }

    private var historyCard: some View {
        cardContainer {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    cardTitle("CHORD HISTORY")
                    Spacer()
                    Text("recent")
                        .font(.caption2)
                        .foregroundStyle(Color.Trillium.ashLight)
                }

                if session.chordHistory.isEmpty {
                    Text("Play or sing a chord to build history")
                        .font(.caption)
                        .foregroundStyle(Color.Trillium.ash)
                        .padding(.vertical, 6)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(session.chordHistory.enumerated()), id: \.element.id) { idx, item in
                                let isLatest = idx == session.chordHistory.count - 1
                                Text(item.label)
                                    .font(.caption.weight(isLatest ? .semibold : .regular))
                                    .foregroundStyle(isLatest ? Color.Trillium.warmWhite : Color.Trillium.ashLight)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7)
                                            .fill(isLatest ? Color.Trillium.signal.opacity(0.22) : Color.Trillium.black)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(isLatest ? Color.Trillium.signal : Color.Trillium.unavailable.opacity(0.5), lineWidth: 1)
                                    )
                            }
                        }
                    }
                }

                HStack {
                    cardTitle("KEY HISTORY")
                    Spacer()
                    Text(session.snapshot.keyDetected ? "\(session.snapshot.keyLabel) (\(session.snapshot.camelotCode))" : "--")
                        .font(.caption2)
                        .foregroundStyle(Color.Trillium.ashLight)
                }
                .padding(.top, 2)

                HStack(spacing: 6) {
                    if session.keyHistory.isEmpty {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.Trillium.black)
                            .frame(height: 28)
                            .overlay(
                                Text("Waiting for tonal center")
                                    .font(.caption2)
                                    .foregroundStyle(Color.Trillium.ash)
                            )
                    } else {
                        ForEach(session.keyHistory) { item in
                            Text("\(item.label)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.Trillium.warmWhite)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(Color.Trillium.signal.opacity(0.18))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(Color.Trillium.signal.opacity(0.8), lineWidth: 1)
                                )
                        }
                    }
                }
            }
        }
    }

    private var traceAndLevelCard: some View {
        let s = session.snapshot
        let dbfsText = s.rmsDbfs <= -90 ? "-inf dBFS" : String(format: "%.0f dBFS", s.rmsDbfs)
        let levelFrac = CGFloat(max(0.02, min(1.0, (s.rmsDbfs + 60.0) / 60.0)))

        return cardContainer {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    cardTitle("PITCH TRACE")
                    Spacer()
                    if s.pitchDetected {
                        Text("\(s.noteLabel)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.Trillium.ashLight)
                    }
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(session.pitchTrace.enumerated()), id: \.offset) { _, val in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(val > 0.5 ? Color.Trillium.amber : Color.Trillium.unavailable)
                            .frame(maxWidth: .infinity)
                            .frame(height: max(4, CGFloat(val) * 44))
                    }
                }
                .frame(height: 46, alignment: .bottom)

                HStack {
                    cardTitle("INPUT LEVEL")
                    Spacer()
                    Text(dbfsText)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.Trillium.ashLight)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.Trillium.black).frame(height: 6)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.Trillium.connected, Color.Trillium.amber, Color.Trillium.signal],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * levelFrac, height: 6)
                    }
                }
                .frame(height: 6)
            }
        }
    }

    // MARK: - Helpers

    private func cardTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .tracking(0.6)
            .foregroundStyle(Color.Trillium.ashLight)
    }

    private func confidenceBar(value: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.Trillium.black).frame(height: 4)
                Capsule()
                    .fill(Color.Trillium.signal)
                    .frame(width: geo.size.width * max(0, min(1, value)), height: 4)
            }
        }
        .frame(height: 4)
    }

    private func cardContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.Trillium.graphite))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.Trillium.warmWhite.opacity(0.06), lineWidth: 1))
    }
}

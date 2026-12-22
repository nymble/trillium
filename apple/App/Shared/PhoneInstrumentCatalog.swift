// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// The instruments this device plays by itself, listed on the Instruments
// screen. One entry per instrument, so adding one is a single catalog line
// plus its tile and destination in PhoneHomeView.

import SwiftUI
import TrillKit

/// An instrument played on this device (no board needed).
enum PhoneInstrument: String, CaseIterable, Identifiable {
    case handpan
    #if os(iOS)
    case motion
    #endif

    var id: String { rawValue }

    var name: String {
        switch self {
        case .handpan: return "Handpan"
        #if os(iOS)
        case .motion: return "Motion"
        #endif
        }
    }

    /// Short line under the name: how it is played, or its current scale.
    var subtitle: String {
        switch self {
        case .handpan: return PhoneHandpanSettings.load().title
        #if os(iOS)
        case .motion: return "Roll, shake and tap"
        #endif
        }
    }

    /// Motion uses Core Motion, which macOS does not offer.
    static var available: [PhoneInstrument] { allCases }
}

/// One instrument tile: a thumbnail, the name and a short subtitle. The
/// whole tile is the button that opens the instrument.
struct InstrumentTile<Thumbnail: View>: View {
    var instrument: PhoneInstrument
    var subtitle: String
    @ViewBuilder var thumbnail: Thumbnail

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            thumbnail
                .frame(maxWidth: .infinity)
                .frame(height: 104)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(instrument.name)
                    .font(.headline)
                    .foregroundStyle(Color.Trillium.warmWhite)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.Trillium.ashLight)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.Trillium.graphite))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.Trillium.warmWhite.opacity(0.06), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}

/// The Handpan tile thumbnail: the disc at rest in the saved scale.
struct HandpanThumbnail: View {
    var settings: PhoneHandpanSettings

    var body: some View {
        HandpanDisc(handpan: PhoneHandpan(settings: settings), strikes: [], date: Date(),
                    labels: false, reduceMotion: true)
            .frame(width: 104, height: 104)
    }
}

/// A tile thumbnail drawn from an SF Symbol, for instruments without artwork yet.
struct SymbolThumbnail: View {
    var symbol: String

    var body: some View {
        ZStack {
            Circle().fill(Color.Trillium.black.opacity(0.45))
            Circle().stroke(Color.Trillium.signal.opacity(0.35), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Color.Trillium.signal)
        }
        .frame(width: 104, height: 104)
    }
}

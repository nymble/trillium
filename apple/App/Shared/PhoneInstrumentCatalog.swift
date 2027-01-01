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
    case hex
    case tonnetz
    case cubeDance
    #if os(iOS)
    case motion
    #endif
    case analysis

    var id: String { rawValue }

    var name: String {
        switch self {
        case .handpan: return "Handpan"
        case .hex: return "Hex 3-4-7"
        case .tonnetz: return "Tonnetz"
        case .cubeDance: return "Cube Dance"
        #if os(iOS)
        case .motion: return "Motion"
        #endif
        case .analysis: return "Analysis"
        }
    }

    /// Short line under the name: how it is played, or its current configuration.
    var subtitle: String {
        switch self {
        case .handpan: return PhoneHandpanSettings.load().title
        case .hex:
            let center = HexLayout(transpose: HexSettings.load().transpose).centerNoteName
            return "Compact 3-4-7 · \(center)"
        case .tonnetz: return "Triads & P / L / R lattice"
        case .cubeDance: return "28-chord voice leading"
        #if os(iOS)
        case .motion: return "Tilt, downbeat and touch"
        #endif
        case .analysis: return "Notes, chords, key & MIDI"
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

/// The Hex 3-4-7 tile thumbnail: a miniature flat-top hex cluster highlighting
/// roots in signal orange and fifths in warm amber.
struct HexThumbnail: View {
    var body: some View {
        Canvas { context, size in
            let cols = 4, rows = 3
            let r = min(Double(size.width) / 7.2, Double(size.height) / (3.8 * 3.0.squareRoot()))
            let dy = 3.0.squareRoot() * r
            let ox = (Double(size.width) - (2 + Double(cols - 1) * 1.5) * r) / 2
            let oy = (Double(size.height) - (Double(rows) + 0.5) * dy) / 2
            let fifthColor = Color.Trillium.amber

            for row in 0..<rows {
                for col in 0..<cols {
                    let cx = ox + r + Double(col) * 1.5 * r
                    let cy = oy + dy * (Double(row) + (col % 2 == 1 ? 0.5 : 1.0))
                    let verts = HexLayout.vertices(center: HexPoint(x: cx, y: cy), radius: r * 0.88)
                    var path = Path()
                    if let first = verts.first {
                        path.move(to: CGPoint(x: first.x, y: first.y))
                        for pt in verts.dropFirst() { path.addLine(to: CGPoint(x: pt.x, y: pt.y)) }
                        path.closeSubpath()
                    }
                    let isRoot = (col == 0 && row == 1) || (col == 3 && row == 2)
                    let isFifth = (col == 2 && row == 1)
                    let fill: Color = isRoot
                        ? Color.Trillium.signal.opacity(0.65)
                        : (isFifth ? fifthColor.opacity(0.32) : Color.Trillium.black.opacity(0.5))
                    let stroke: Color = isRoot
                        ? Color.Trillium.signal
                        : (isFifth ? fifthColor.opacity(0.7) : Color.Trillium.warmWhite.opacity(0.16))
                    context.fill(path, with: .color(fill))
                    context.stroke(path, with: .color(stroke), lineWidth: 1)
                }
            }
        }
        .frame(width: 120, height: 104)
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

/// Analysis tile thumbnail: miniature 12-bar chroma preview with chord tones highlighted.
struct AnalysisThumbnail: View {
    private let heights: [CGFloat] = [0.35, 0.14, 0.30, 0.12, 0.72, 0.36, 0.15, 0.38, 0.16, 0.96, 0.18, 0.34]
    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<12, id: \.self) { i in
                let color: Color = i == 9 ? Color.Trillium.signal : ((i == 0 || i == 4 || i == 7) ? Color.Trillium.amber : Color.Trillium.unavailable)
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(color)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(8, heights[i] * 78))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.Trillium.black))
    }
}

/// The Tonnetz tile thumbnail: triangular lattice with highlighted major/minor triads.
struct TonnetzThumbnail: View {
    var body: some View {
        Canvas { context, size in
            let w = Double(size.width), h = Double(size.height)
            let s = min(w / 3.2, h / 2.2)
            let dy = s * 3.0.squareRoot() / 2.0
            let ox = w / 2.0 - s * 0.75
            let oy = h / 2.0 + dy * 0.45
            func pt(_ u: Double, _ v: Double) -> CGPoint {
                CGPoint(x: ox + (u + 0.5 * v) * s, y: oy - v * dy)
            }
            // Highlight C major (up) and Em (down)
            var maj = Path()
            maj.move(to: pt(0, 0)); maj.addLine(to: pt(1, 0)); maj.addLine(to: pt(0, 1)); maj.closeSubpath()
            context.fill(maj, with: .color(Color.Trillium.signal.opacity(0.45)))
            context.stroke(maj, with: .color(Color.Trillium.signal), lineWidth: 1.4)

            var minT = Path()
            minT.move(to: pt(1, 0)); minT.addLine(to: pt(0, 1)); minT.addLine(to: pt(1, 1)); minT.closeSubpath()
            context.fill(minT, with: .color(Color(red: 0.23, green: 0.51, blue: 0.84).opacity(0.40)))
            context.stroke(minT, with: .color(Color(red: 0.23, green: 0.51, blue: 0.84)), lineWidth: 1.4)

            let pts: [(CGPoint, Color)] = [
                (pt(0, 0), Color.Trillium.signal),
                (pt(1, 0), Color(red: 0.23, green: 0.51, blue: 0.84)),
                (pt(0, 1), Color(red: 0.28, green: 0.70, blue: 0.34)),
                (pt(1, 1), Color(red: 0.88, green: 0.32, blue: 0.46)),
                (pt(-0.5, 0.5), Color.Trillium.amber),
            ]
            for (p, col) in pts {
                let c = Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
                context.fill(c, with: .color(col))
            }
        }
    }
}

/// The Cube Dance tile thumbnail: 4-cube circular ring with 4 amber augmented bridges.
struct CubeDanceThumbnail: View {
    var body: some View {
        Canvas { context, size in
            let cx = Double(size.width) / 2.0
            let cy = Double(size.height) / 2.0
            let r = min(cx, cy) * 0.72
            let ring = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            context.stroke(ring, with: .color(Color.Trillium.warmWhite.opacity(0.18)), lineWidth: 1.2)

            for h in 0..<12 {
                let a = -Double.pi / 2.0 + Double(h) * (2.0 * Double.pi / 12.0)
                let px = cx + r * cos(a)
                let py = cy + r * sin(a)
                let isAug = (h % 3 == 0)
                let isMaj = (h % 3 == 2)
                let nr: Double = isAug ? 5.5 : 3.8
                let col: Color = isAug ? Color.Trillium.amber : (isMaj ? Color.Trillium.signal : Color(red: 0.23, green: 0.51, blue: 0.84))
                let dot = Path(ellipseIn: CGRect(x: px - nr, y: py - nr, width: nr * 2, height: nr * 2))
                context.fill(dot, with: .color(col))
            }
        }
    }
}

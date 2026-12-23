// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Compact Harmonic-Wicki Hybrid (3-4-7) flat-top hexagonal keyboard:
// 7 columns x 5 rows (35 keys) designed for landscape iPhone thumb play.
//
// Axis intervals (flat-top hexagons, even 1-based columns shifted up 1/2 hex):
//   Up-Right   (dq = +1, dr = -1): +4 semitones (Major 3rd)
//   Down-Right (dq = +1, dr =  0): +3 semitones (Minor 3rd)
//   Straight Up   (dq = 0, dr = -1): +1 semitone (Chromatic step up)
//   Straight Down (dq = 0, dr = +1): -1 semitone (Chromatic step down)
//
// With q = col and r = row - ((col + 1) / 2), MIDI = 62 + 3*q - r + transpose,
// centering C4 (60) at Row 3, Col 1 (row = 2, col = 0) and spanning A#3..B5.

import Foundation

/// Interval role relative to the layout's root pitch class (for colour coding).
public enum HexIntervalRole: Equatable, Hashable, Sendable {
    case root
    case fifth
    case other
}

/// One hexagon key in the 7x5 3-4-7 layout.
public struct HexKey: Hashable, Identifiable, Sendable {
    public let col: Int
    public let row: Int
    public let q: Int
    public let r: Int
    public let midi: UInt8
    public let role: HexIntervalRole

    public var id: Int { row * HexLayout.columns + col }
    public var noteName: String { NoteName.name(midi) }

    public init(col: Int, row: Int, q: Int, r: Int, midi: UInt8, role: HexIntervalRole) {
        self.col = col
        self.row = row
        self.q = q
        self.r = r
        self.midi = midi
        self.role = role
    }
}

/// 2D point in layout coordinates (no CoreGraphics dependency so Linux tests run).
public struct HexPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Geometry and note map for the 7x5 Compact Harmonic-Wicki Hybrid (3-4-7).
public struct HexLayout: Equatable, Sendable {
    public static let columns = 7
    public static let rows = 5
    /// C4 at Row 3, Col 1 (row = 2, col = 0).
    public static let defaultCenterMIDI = 60
    /// Default left and right palm-rejection padding in points.
    public static let defaultEdgePadding = 20.0
    /// Default touch hit-box expansion (15% overlap for smooth slides/glissando).
    public static let defaultTouchOverlap = 0.15

    /// Semitone transpose relative to C4-centered default (0 = C4).
    public let transpose: Int
    /// Root pitch class (0 = C, ..., 11 = B) for interval role highlighting.
    public let rootPitchClass: Int
    /// All 35 keys in row-major order (row 0..<5, col 0..<7).
    public let keys: [HexKey]

    public init(transpose: Int = 0) {
        let clamped = max(-24, min(24, transpose))
        self.transpose = clamped
        let rootPC = ((Self.defaultCenterMIDI + clamped) % 12 + 12) % 12
        self.rootPitchClass = rootPC

        var built: [HexKey] = []
        built.reserveCapacity(Self.columns * Self.rows)
        for row in 0..<Self.rows {
            for col in 0..<Self.columns {
                let q = col
                let r = row - ((col + 1) / 2)
                let rawMIDI = 62 + 3 * q - r + clamped
                let midi = UInt8(max(0, min(127, rawMIDI)))
                let interval = (Int(midi) - rootPC + 120) % 12
                let role: HexIntervalRole
                if interval == 0 {
                    role = .root
                } else if interval == 7 {
                    role = .fifth
                } else {
                    role = .other
                }
                built.append(HexKey(col: col, row: row, q: q, r: r, midi: midi, role: role))
            }
        }
        self.keys = built
    }

    public func key(col: Int, row: Int) -> HexKey? {
        guard (0..<Self.columns).contains(col), (0..<Self.rows).contains(row) else { return nil }
        return keys[row * Self.columns + col]
    }

    /// Name of the centered root note (e.g. "C4").
    public var centerNoteName: String {
        NoteName.name(UInt8(max(0, min(127, Self.defaultCenterMIDI + transpose))))
    }

    // MARK: Flat-top hexagon geometry

    /// Circumradius R of one flat-top hexagon that fits the 7x5 grid inside
    /// a rectangle of (width x height) with edge padding.
    /// Total width = 11 * R; total height = 5.5 * sqrt(3) * R.
    public static func hexRadius(width: Double, height: Double,
                                 edgePadding: Double = defaultEdgePadding,
                                 verticalPadding: Double = 8.0) -> Double {
        let availW = max(0, width - 2 * edgePadding)
        let availH = max(0, height - 2 * verticalPadding)
        guard availW > 0, availH > 0 else { return 0 }
        let rW = availW / 11.0
        let rH = availH / (5.5 * 3.0.squareRoot())
        return min(rW, rH)
    }

    /// Center point of a hexagon key inside (width x height).
    public static func center(col: Int, row: Int, width: Double, height: Double,
                              edgePadding: Double = defaultEdgePadding,
                              verticalPadding: Double = 8.0) -> HexPoint {
        let r = hexRadius(width: width, height: height, edgePadding: edgePadding, verticalPadding: verticalPadding)
        let dy = 3.0.squareRoot() * r
        let gridW = 11.0 * r
        let gridH = 5.5 * dy
        let ox = max(edgePadding, (width - gridW) / 2.0)
        let oy = max(verticalPadding, (height - gridH) / 2.0)
        let cx = ox + r + Double(col) * 1.5 * r
        let cy = oy + dy * (Double(row) + (col % 2 == 1 ? 0.5 : 1.0))
        return HexPoint(x: cx, y: cy)
    }

    /// Six vertices of a flat-top hexagon centered at (cx, cy) with radius R.
    public static func vertices(center: HexPoint, radius: Double) -> [HexPoint] {
        (0..<6).map { i in
            let angle = Double(i) * .pi / 3.0
            return HexPoint(x: center.x + radius * cos(angle),
                            y: center.y + radius * sin(angle))
        }
    }

    /// Hit-test a touch at (x, y) inside (width x height).
    /// Respects left/right palm edge padding and enlarges hit-boxes by
    /// `touchOverlap` (default 15%) around the nearest hex center so sliding
    /// across adjacent cells triggers smooth legato/chords without dead zones.
    public func key(atX x: Double, y: Double, width: Double, height: Double,
                    edgePadding: Double = defaultEdgePadding,
                    verticalPadding: Double = 8.0,
                    touchOverlap: Double = defaultTouchOverlap) -> HexKey? {
        guard x >= edgePadding, x <= width - edgePadding else { return nil }
        let r = Self.hexRadius(width: width, height: height, edgePadding: edgePadding, verticalPadding: verticalPadding)
        guard r > 0 else { return nil }
        let maxDist = r * (1.0 + max(0, touchOverlap))
        let maxDistSq = maxDist * maxDist

        var best: HexKey?
        var bestDistSq = Double.infinity
        for k in keys {
            let c = Self.center(col: k.col, row: k.row, width: width, height: height,
                                edgePadding: edgePadding, verticalPadding: verticalPadding)
            let dx = x - c.x
            let dy = y - c.y
            let dSq = dx * dx + dy * dy
            if dSq <= maxDistSq && dSq < bestDistSq {
                bestDistSq = dSq
                best = k
            }
        }
        return best
    }
}

/// Saved configuration for the 3-4-7 Hex instrument.
public struct HexSettings: Codable, Equatable, Sendable {
    /// Semitone transpose relative to C4 (-12...12).
    public var transpose: Int = 0
    /// MIDI channel (0...15).
    public var channel: Int = 0
    /// Built-in voice used when playing locally.
    public var voice: SynthVoiceKind = .handpan
    /// Slide/glissando across adjacent hexes while dragging a thumb.
    public var slideMode: Bool = true
    /// Where notes go (this device, MIDI out, or both).
    public var output: HandpanOutput = .builtIn

    public init() {}

    public static let defaultsKey = "phoneHex.v1"

    public static func load(_ defaults: UserDefaults = .standard) -> HexSettings {
        guard let d = defaults.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(HexSettings.self, from: d) else { return HexSettings() }
        return s
    }

    public func save(_ defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.defaultsKey) }
    }
}

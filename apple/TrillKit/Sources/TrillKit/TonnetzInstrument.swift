// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// 12-TET triangular Tonnetz music-theory model, geometry, hit-testing,
// and neo-Riemannian P/L/R transformation logic.

import Foundation

/// Canonical neo-Riemannian triadic transformations (edge reflections on the Tonnetz).
public enum NeoRiemannianOp: String, CaseIterable, Equatable, Hashable, Sendable {
    /// Parallel: flips across the horizontal perfect-fifth edge (±1 semitone).
    case parallel = "P"
    /// Leading-Tone Exchange: flips across the minor-third edge (±1 semitone).
    case leadingTone = "L"
    /// Relative: flips across the major-third edge (±2 semitones).
    case relative = "R"

    public var fullName: String {
        switch self {
        case .parallel: return "Parallel"
        case .leadingTone: return "Leading-Tone"
        case .relative: return "Relative"
        }
    }

    public var semitoneDistance: Int {
        switch self {
        case .parallel, .leadingTone: return 1
        case .relative: return 2
        }
    }
}

/// Triad quality shared by Tonnetz and Cube Dance instruments.
public enum TriadQuality: String, CaseIterable, Equatable, Hashable, Sendable {
    case major
    case minor
    case augmented

    public var shortSuffix: String {
        switch self {
        case .major: return ""
        case .minor: return "m"
        case .augmented: return "+"
        }
    }

    public var fullName: String {
        switch self {
        case .major: return "Major"
        case .minor: return "Minor"
        case .augmented: return "Augmented"
        }
    }
}

/// Pitch-class spelling helper (0 = C ... 11 = B) using clean accidentals.
public enum PitchClassSpell {
    public static let names: [String] = [
        "C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"
    ]

    public static func name(_ pc: Int) -> String {
        names[((pc % 12) + 12) % 12]
    }
}

/// One vertex on the triangular Tonnetz lattice.
public struct TonnetzNode: Hashable, Identifiable, Sendable {
    public let u: Int
    public let v: Int
    public let pitchClass: Int
    public let midi: UInt8

    public var id: String { "\(u),\(v)" }
    public var noteName: String { PitchClassSpell.name(pitchClass) }
    public var fullNoteName: String { NoteName.name(midi) }

    public init(u: Int, v: Int, pitchClass: Int, midi: UInt8) {
        self.u = u
        self.v = v
        self.pitchClass = ((pitchClass % 12) + 12) % 12
        self.midi = midi
    }
}

/// One minimal triangle on the Tonnetz: upward = Major triad, downward = Minor triad.
public struct TonnetzTriangle: Hashable, Identifiable, Sendable {
    public let u: Int
    public let v: Int
    public let isMajor: Bool
    public let vertices: [TonnetzNode]
    public let rootPitchClass: Int
    public let midiNotes: [UInt8]

    public var id: String { "\(u),\(v),\(isMajor ? "M" : "m")" }
    public var quality: TriadQuality { isMajor ? .major : .minor }
    public var chordName: String { "\(PitchClassSpell.name(rootPitchClass))\(quality.shortSuffix)" }
    public var fullChordName: String { "\(PitchClassSpell.name(rootPitchClass)) \(quality.fullName)" }
    public var pitchClasses: Set<Int> { Set(vertices.map(\.pitchClass)) }

    public init(u: Int, v: Int, isMajor: Bool, vertices: [TonnetzNode], rootPitchClass: Int, midiNotes: [UInt8]) {
        self.u = u
        self.v = v
        self.isMajor = isMajor
        self.vertices = vertices
        self.rootPitchClass = ((rootPitchClass % 12) + 12) % 12
        self.midiNotes = midiNotes
    }

    /// Returns the P, L, or R operation if `other` shares an edge with this triangle.
    public func transformation(to other: TonnetzTriangle) -> NeoRiemannianOp? {
        guard isMajor != other.isMajor else { return nil }
        if isMajor {
            if other.u == u && other.v == v - 1 { return .parallel }
            if other.u == u && other.v == v { return .leadingTone }
            if other.u == u - 1 && other.v == v { return .relative }
        } else {
            if other.u == u && other.v == v + 1 { return .parallel }
            if other.u == u && other.v == v { return .leadingTone }
            if other.u == u + 1 && other.v == v { return .relative }
        }
        return nil
    }
}

/// Result of touching the Tonnetz surface: either a single pitch vertex or a triad triangle.
public enum TonnetzHit: Equatable, Hashable, Sendable {
    case node(TonnetzNode)
    case triangle(TonnetzTriangle)
}

/// Lattice geometry, note voicing, and hit-testing for the playable Tonnetz.
public struct TonnetzLayout: Equatable, Sendable {
    public let transpose: Int
    public let baseOctave: Int
    public let uRange: ClosedRange<Int>
    public let vRange: ClosedRange<Int>
    public let nodes: [TonnetzNode]
    public let triangles: [TonnetzTriangle]

    private let nodeLookup: [String: TonnetzNode]

    public init(transpose: Int = 0, baseOctave: Int = 4,
                uRange: ClosedRange<Int> = -2...3, vRange: ClosedRange<Int> = -2...2) {
        let clampedTranspose = max(-12, min(12, transpose))
        let clampedOctave = max(2, min(6, baseOctave))
        self.transpose = clampedTranspose
        self.baseOctave = clampedOctave
        self.uRange = uRange
        self.vRange = vRange

        let baseC = (clampedOctave + 1) * 12 // C4 = 60
        var builtNodes: [TonnetzNode] = []
        var lookup: [String: TonnetzNode] = [:]

        for v in vRange {
            for u in uRange {
                let pc = ((7 * u + 4 * v + clampedTranspose) % 12 + 12) % 12
                // Keep pitches clustered in a musical two-octave window around baseOctave.
                let octaveShift = (v >= 2 ? 1 : (v <= -2 ? -1 : 0))
                let rawMIDI = baseC + pc + octaveShift * 12
                let midi = UInt8(max(24, min(108, rawMIDI)))
                let node = TonnetzNode(u: u, v: v, pitchClass: pc, midi: midi)
                builtNodes.append(node)
                lookup[node.id] = node
            }
        }
        self.nodes = builtNodes
        self.nodeLookup = lookup

        var builtTriangles: [TonnetzTriangle] = []
        for v in vRange {
            for u in uRange {
                // Upward-pointing Major triangle: (u,v), (u+1,v), (u,v+1)
                if let n0 = lookup["\(u),\(v)"],
                   let n1 = lookup["\(u + 1),\(v)"],
                   let n2 = lookup["\(u),\(v + 1)"] {
                    let midiNotes = Self.voiceTriad(rootPC: n0.pitchClass, isMajor: true, baseC: baseC)
                    builtTriangles.append(TonnetzTriangle(
                        u: u, v: v, isMajor: true,
                        vertices: [n0, n1, n2],
                        rootPitchClass: n0.pitchClass,
                        midiNotes: midiNotes
                    ))
                }
                // Downward-pointing Minor triangle: (u,v+1), (u+1,v), (u+1,v+1)
                if let m0 = lookup["\(u),\(v + 1)"],
                   let m1 = lookup["\(u + 1),\(v)"],
                   let m2 = lookup["\(u + 1),\(v + 1)"] {
                    let midiNotes = Self.voiceTriad(rootPC: m0.pitchClass, isMajor: false, baseC: baseC)
                    builtTriangles.append(TonnetzTriangle(
                        u: u, v: v, isMajor: false,
                        vertices: [m0, m1, m2],
                        rootPitchClass: m0.pitchClass,
                        midiNotes: midiNotes
                    ))
                }
            }
        }
        self.triangles = builtTriangles
    }

    public func node(u: Int, v: Int) -> TonnetzNode? {
        nodeLookup["\(u),\(v)"]
    }

    /// Close-position triad voicing anchored near `baseC`.
    public static func voiceTriad(rootPC: Int, isMajor: Bool, baseC: Int) -> [UInt8] {
        let r = ((rootPC % 12) + 12) % 12
        let rootMIDI = baseC + r - (r >= 9 ? 12 : 0)
        let third = rootMIDI + (isMajor ? 4 : 3)
        let fifth = rootMIDI + 7
        return [rootMIDI, third, fifth].map { UInt8(max(24, min(108, $0))) }
    }

    /// Smooth voice leading between two adjacent triangles: keeps common pitch classes
    /// at their current MIDI note numbers and shifts the changing voice by the smallest step.
    public static func smoothVoiceLeading(from prevMIDI: [UInt8], to target: TonnetzTriangle, baseOctave: Int) -> [UInt8] {
        let targetPCs = [
            target.rootPitchClass,
            (target.rootPitchClass + (target.isMajor ? 4 : 3)) % 12,
            (target.rootPitchClass + 7) % 12
        ]
        guard prevMIDI.count == 3 else { return target.midiNotes }
        let targetSet = Set(targetPCs)
        var kept: [UInt8] = []
        var keptPCs: Set<Int> = []
        var departing: [UInt8] = []

        for m in prevMIDI {
            let pc = Int(m) % 12
            if targetSet.contains(pc) && !keptPCs.contains(pc) {
                kept.append(m)
                keptPCs.insert(pc)
            } else {
                departing.append(m)
            }
        }
        let missingPCs = targetPCs.filter { !keptPCs.contains($0) }
        guard kept.count == 2, departing.count == 1, missingPCs.count == 1 else {
            return target.midiNotes
        }
        let oldM = Int(departing[0])
        let newPC = missingPCs[0]
        var diff = ((newPC - (oldM % 12)) + 12) % 12
        if diff > 6 { diff -= 12 }
        var candidate = oldM + diff
        // Keep voicing inside a comfortable mid register
        let center = (baseOctave + 1) * 12 + 4
        if candidate < center - 14 { candidate += 12 }
        if candidate > center + 16 { candidate -= 12 }
        var result = kept + [UInt8(max(24, min(108, candidate)))]
        result.sort()
        return result
    }

    // MARK: Viewport geometry

    /// Edge length `s` and origin so the entire lattice fits with comfortable padding.
    public func metrics(width: Double, height: Double, padding: Double = 24.0) -> (spacing: Double, ox: Double, oy: Double, rotated: Bool) {
        let availW = max(1, width - 2 * padding)
        let availH = max(1, height - 2 * padding)

        // Compute normalized bounds for (xNorm = u + 0.5*v, yNorm = -v * sqrt(3)/2)
        let sqrt3Over2 = 3.0.squareRoot() / 2.0
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for n in nodes {
            let xn = Double(n.u) + 0.5 * Double(n.v)
            let yn = -Double(n.v) * sqrt3Over2
            minX = min(minX, xn); maxX = max(maxX, xn)
            minY = min(minY, yn); maxY = max(maxY, yn)
        }
        let baseSpanX = max(1.0, maxX - minX)
        let baseSpanY = max(1.0, maxY - minY)
        let normal = min(availW / baseSpanX, availH / baseSpanY)
        let rotated = min(availW / baseSpanY, availH / baseSpanX)
        let rotate = rotated > normal
        // Rotate 90 degrees: (x, y) becomes (-y, x).
        let spanX = rotate ? baseSpanY : baseSpanX
        let spanY = rotate ? baseSpanX : baseSpanY
        let spacing = max(normal, rotated)
        let originX = rotate ? -maxY : minX
        let originY = rotate ? minX : minY
        let ox = (width - spanX * spacing) / 2.0 - originX * spacing
        let oy = (height - spanY * spacing) / 2.0 - originY * spacing
        return (spacing, ox, oy, rotate)
    }

    public func position(u: Int, v: Int, width: Double, height: Double, padding: Double = 24.0) -> HexPoint {
        let m = metrics(width: width, height: height, padding: padding)
        var xn = Double(u) + 0.5 * Double(v)
        var yn = -Double(v) * (3.0.squareRoot() / 2.0)
        if m.rotated {
            (xn, yn) = (-yn, xn)
        }
        let x = m.ox + xn * m.spacing
        let y = m.oy + yn * m.spacing
        return HexPoint(x: x, y: y)
    }

    public func nodeRadius(width: Double, height: Double, padding: Double = 24.0) -> Double {
        let s = metrics(width: width, height: height, padding: padding).spacing
        return max(12.0, min(26.0, s * 0.22))
    }

    public func centroid(of tri: TonnetzTriangle, width: Double, height: Double, padding: Double = 24.0) -> HexPoint {
        let pts = tri.vertices.map { position(u: $0.u, v: $0.v, width: width, height: height, padding: padding) }
        let cx = pts.reduce(0.0) { $0 + $1.x } / Double(pts.count)
        let cy = pts.reduce(0.0) { $0 + $1.y } / Double(pts.count)
        return HexPoint(x: cx, y: cy)
    }

    /// Hit-test a touch at (x, y). Vertex discs win first for single-note play;
    /// triangle interiors trigger full triads and P/L/R edge slides.
    public func hitTest(x: Double, y: Double, width: Double, height: Double, padding: Double = 24.0) -> TonnetzHit? {
        guard width > 0, height > 0 else { return nil }
        let hitR = nodeRadius(width: width, height: height, padding: padding) * 1.15
        let hitRSq = hitR * hitR

        var closestNode: TonnetzNode?
        var closestDistSq = Double.infinity
        for n in nodes {
            let p = position(u: n.u, v: n.v, width: width, height: height, padding: padding)
            let dx = x - p.x, dy = y - p.y
            let dSq = dx * dx + dy * dy
            if dSq <= hitRSq && dSq < closestDistSq {
                closestDistSq = dSq
                closestNode = n
            }
        }
        if let node = closestNode {
            return .node(node)
        }

        for tri in triangles {
            let a = position(u: tri.vertices[0].u, v: tri.vertices[0].v, width: width, height: height, padding: padding)
            let b = position(u: tri.vertices[1].u, v: tri.vertices[1].v, width: width, height: height, padding: padding)
            let c = position(u: tri.vertices[2].u, v: tri.vertices[2].v, width: width, height: height, padding: padding)
            if Self.pointInTriangle(px: x, py: y, a: a, b: b, c: c) {
                return .triangle(tri)
            }
        }
        return nil
    }

    private static func pointInTriangle(px: Double, py: Double, a: HexPoint, b: HexPoint, c: HexPoint) -> Bool {
        func sign(_ p1x: Double, _ p1y: Double, _ p2: HexPoint, _ p3: HexPoint) -> Double {
            (p1x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1y - p3.y)
        }
        let d1 = sign(px, py, a, b)
        let d2 = sign(px, py, b, c)
        let d3 = sign(px, py, c, a)
        let hasNeg = (d1 < 0) || (d2 < 0) || (d3 < 0)
        let hasPos = (d1 > 0) || (d2 > 0) || (d3 > 0)
        return !(hasNeg && hasPos)
    }
}

/// Saved configuration for the Tonnetz instrument.
public struct TonnetzSettings: Codable, Equatable, Sendable {
    public var transpose: Int = 0
    public var baseOctave: Int = 4
    public var showAnnotations: Bool = true
    public var smoothVoiceLeading: Bool = true
    public var voice: SynthVoiceKind = .handpan
    public var output: HandpanOutput = .builtIn
    public var channel: Int = 0

    public init() {}

    public static let defaultsKey = "phoneTonnetz.v1"

    public static func load(_ defaults: UserDefaults = .standard) -> TonnetzSettings {
        guard let d = defaults.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(TonnetzSettings.self, from: d) else { return TonnetzSettings() }
        return s
    }

    public func save(_ defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.defaultsKey) }
    }
}

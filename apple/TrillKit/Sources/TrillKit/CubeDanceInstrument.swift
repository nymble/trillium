// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Douthett & Steinbach's Cube Dance (1998): the 28-node, 48-edge
// single-semitone voice-leading graph of 12 major, 12 minor, and
// 4 augmented triads arranged on the 12-hour pitch-class-sum clock.

import Foundation

/// One chord vertex in Cube Dance (major, minor, or augmented triad).
public struct CubeDanceNode: Hashable, Identifiable, Sendable {
    public let id: String
    public let quality: TriadQuality
    public let rootPitchClass: Int
    public let pitchClasses: [Int]
    public let clockHour: Int
    public let radialLane: Int

    public var label: String {
        "\(PitchClassSpell.name(rootPitchClass))\(quality.shortSuffix)"
    }

    public var fullName: String {
        "\(PitchClassSpell.name(rootPitchClass)) \(quality.fullName)"
    }

    public var noteNames: String {
        pitchClasses.map { PitchClassSpell.name($0) }.joined(separator: " · ")
    }

    public init(id: String, quality: TriadQuality, rootPitchClass: Int, pitchClasses: [Int], clockHour: Int, radialLane: Int) {
        self.id = id
        self.quality = quality
        self.rootPitchClass = ((rootPitchClass % 12) + 12) % 12
        self.pitchClasses = pitchClasses.map { (($0 % 12) + 12) % 12 }
        self.clockHour = ((clockHour % 12) + 12) % 12
        self.radialLane = radialLane
    }
}

/// An undirected single-semitone voice-leading edge between two Cube Dance nodes.
public struct CubeDanceEdge: Hashable, Identifiable, Sendable {
    public let id: String
    public let a: String
    public let b: String
    public let isAugmentedBridge: Bool

    public init(a: String, b: String, isAugmentedBridge: Bool) {
        let ordered = a < b ? (a, b) : (b, a)
        self.id = "\(ordered.0)-\(ordered.1)"
        self.a = ordered.0
        self.b = ordered.1
        self.isAugmentedBridge = isAugmentedBridge
    }
}

/// Exact single-semitone voice-leading transition between two adjacent Cube Dance chords.
public struct VoiceLeadingStep: Equatable, Hashable, Sendable {
    public let from: CubeDanceNode
    public let to: CubeDanceNode
    public let fromPitchClass: Int
    public let toPitchClass: Int
    /// +1 (ascending semitone / clockwise) or -1 (descending semitone / counter-clockwise).
    public let semitoneDelta: Int
    /// "P", "L", or "Aug" (Weitzmann bridge).
    public let operationLabel: String

    public var summary: String {
        let dir = semitoneDelta > 0 ? "+1 st" : "−1 st"
        let fromName = PitchClassSpell.name(fromPitchClass)
        let toName = PitchClassSpell.name(toPitchClass)
        return "\(operationLabel): \(fromName) → \(toName) (\(dir))"
    }
}

/// The complete 28-node, 48-edge Douthett & Steinbach Cube Dance graph.
public struct CubeDanceGraph: Equatable, Sendable {
    public static let shared = CubeDanceGraph()

    public let nodes: [CubeDanceNode]
    public let edges: [CubeDanceEdge]
    private let nodeMap: [String: CubeDanceNode]
    private let adjacency: [String: [String]]

    public init() {
        var built: [CubeDanceNode] = []

        // 4 Augmented triads at clock hours 0, 3, 6, 9 (middle radial lane 1)
        for k in 0..<4 {
            let pcs = [k, (k + 4) % 12, (k + 8) % 12]
            let sum = (pcs[0] + pcs[1] + pcs[2]) % 12
            built.append(CubeDanceNode(
                id: "A\(k)", quality: .augmented,
                rootPitchClass: k, pitchClasses: pcs,
                clockHour: sum, radialLane: 1
            ))
        }

        // Group 12 Minor and 12 Major triads by pitch-class sum mod 12
        var minBySum: [Int: [Int]] = [:]
        var majBySum: [Int: [Int]] = [:]
        for r in 0..<12 {
            let sMin = (3 * r + 10) % 12
            let sMaj = (3 * r + 11) % 12
            minBySum[sMin, default: []].append(r)
            majBySum[sMaj, default: []].append(r)
        }

        for (clock, roots) in minBySum.sorted(by: { $0.key < $1.key }) {
            for (lane, r) in roots.sorted().enumerated() {
                let pcs = [r, (r + 3) % 12, (r + 7) % 12]
                built.append(CubeDanceNode(
                    id: "m\(r)", quality: .minor,
                    rootPitchClass: r, pitchClasses: pcs,
                    clockHour: clock, radialLane: lane
                ))
            }
        }

        for (clock, roots) in majBySum.sorted(by: { $0.key < $1.key }) {
            for (lane, r) in roots.sorted().enumerated() {
                let pcs = [r, (r + 4) % 12, (r + 7) % 12]
                built.append(CubeDanceNode(
                    id: "M\(r)", quality: .major,
                    rootPitchClass: r, pitchClasses: pcs,
                    clockHour: clock, radialLane: lane
                ))
            }
        }

        self.nodes = built
        var map: [String: CubeDanceNode] = [:]
        for n in built { map[n.id] = n }
        self.nodeMap = map

        var builtEdges: [CubeDanceEdge] = []
        var adj: [String: [String]] = [:]
        for i in 0..<built.count {
            for j in (i + 1)..<built.count {
                let a = built[i], b = built[j]
                if Self.singleSemitoneDiff(from: a, to: b) != nil {
                    let isAug = a.quality == .augmented || b.quality == .augmented
                    builtEdges.append(CubeDanceEdge(a: a.id, b: b.id, isAugmentedBridge: isAug))
                    adj[a.id, default: []].append(b.id)
                    adj[b.id, default: []].append(a.id)
                }
            }
        }
        self.edges = builtEdges
        self.adjacency = adj
    }

    public func node(id: String) -> CubeDanceNode? { nodeMap[id] }

    public func neighbors(of id: String) -> [CubeDanceNode] {
        (adjacency[id] ?? []).compactMap { nodeMap[$0] }
    }

    public func areAdjacent(_ aId: String, _ bId: String) -> Bool {
        adjacency[aId]?.contains(bId) ?? false
    }

    /// Returns the exact single-semitone voice-leading step if `from` and `to` are adjacent.
    public func voiceLeadingStep(from: CubeDanceNode, to: CubeDanceNode) -> VoiceLeadingStep? {
        guard let diff = Self.singleSemitoneDiff(from: from, to: to) else { return nil }
        let opLabel: String
        if from.quality == .augmented || to.quality == .augmented {
            opLabel = "Aug"
        } else if from.rootPitchClass == to.rootPitchClass {
            opLabel = "P"
        } else {
            opLabel = "L"
        }
        return VoiceLeadingStep(
            from: from, to: to,
            fromPitchClass: diff.fromPC, toPitchClass: diff.toPC,
            semitoneDelta: diff.delta, operationLabel: opLabel
        )
    }

    private static func singleSemitoneDiff(from a: CubeDanceNode, to b: CubeDanceNode) -> (fromPC: Int, toPC: Int, delta: Int)? {
        let setA = Set(a.pitchClasses)
        let setB = Set(b.pitchClasses)
        let common = setA.intersection(setB)
        guard common.count == 2 else { return nil }
        guard let remA = setA.subtracting(setB).first,
              let remB = setB.subtracting(setA).first else { return nil }
        let d = ((remB - remA) % 12 + 12) % 12
        if d == 1 { return (remA, remB, 1) }
        if d == 11 { return (remA, remB, -1) }
        return nil
    }

    /// Close-position voicing for a node near `baseOctave`.
    public func defaultVoicing(for node: CubeDanceNode, baseOctave: Int) -> [UInt8] {
        let baseC = (max(2, min(6, baseOctave)) + 1) * 12
        let r = node.rootPitchClass
        let rootMIDI = baseC + r - (r >= 9 ? 12 : 0)
        let intervals: [Int]
        switch node.quality {
        case .major: intervals = [0, 4, 7]
        case .minor: intervals = [0, 3, 7]
        case .augmented: intervals = [0, 4, 8]
        }
        return intervals.map { UInt8(max(24, min(108, rootMIDI + $0))) }
    }

    /// Smooth single-semitone voice leading: holds the two common tones at their exact MIDI
    /// pitches and shifts the one moving voice by ±1 semitone.
    public func smoothVoicing(for target: CubeDanceNode, previousNode: CubeDanceNode?,
                              previousMIDI: [UInt8]?, baseOctave: Int) -> [UInt8] {
        guard let prevNode = previousNode,
              let prevMIDI = previousMIDI,
              prevMIDI.count == 3,
              let step = voiceLeadingStep(from: prevNode, to: target) else {
            return defaultVoicing(for: target, baseOctave: baseOctave)
        }
        var next = prevMIDI.map { m -> Int in
            if Int(m) % 12 == step.fromPitchClass {
                return Int(m) + step.semitoneDelta
            }
            return Int(m)
        }
        next.sort()
        // Prevent gradual register drift after many consecutive clockwise/counter-CW loops
        let center = (max(2, min(6, baseOctave)) + 1) * 12 + 4
        let avg = next.reduce(0, +) / 3
        if avg < center - 10 {
            next = next.map { $0 + 12 }
        } else if avg > center + 10 {
            next = next.map { $0 - 12 }
        }
        return next.map { UInt8(max(24, min(108, $0))) }
    }

    // MARK: Circular 12-hour ring geometry

    public func ringMetrics(width: Double, height: Double, padding: Double = 26.0) -> (cx: Double, cy: Double, rIn: Double, rMid: Double, rOut: Double, nodeR: Double) {
        let minDim = max(1, min(width, height) - 2 * padding)
        let rOut = minDim * 0.44
        let rMid = minDim * 0.33
        let rIn  = minDim * 0.22
        let nodeR = max(13.0, min(26.0, minDim * 0.048))
        return (width / 2.0, height / 2.0, rIn, rMid, rOut, nodeR)
    }

    public func position(for node: CubeDanceNode, width: Double, height: Double, padding: Double = 26.0) -> HexPoint {
        let m = ringMetrics(width: width, height: height, padding: padding)
        let radius: Double
        switch node.radialLane {
        case 0: radius = m.rIn
        case 2: radius = m.rOut
        default: radius = m.rMid
        }
        let angle = -Double.pi / 2.0 + Double(node.clockHour) * (2.0 * Double.pi / 12.0)
        let shorter = max(1, min(width, height) - 2 * padding)
        let sx = max(1, min(1.65, (width - 2 * padding) / shorter))
        let sy = max(1, min(1.65, (height - 2 * padding) / shorter))
        return HexPoint(x: m.cx + radius * cos(angle) * sx, y: m.cy + radius * sin(angle) * sy)
    }

    public func node(atX x: Double, y: Double, width: Double, height: Double, padding: Double = 26.0) -> CubeDanceNode? {
        guard width > 0, height > 0 else { return nil }
        let m = ringMetrics(width: width, height: height, padding: padding)
        let hitR = m.nodeR * 1.35
        let hitRSq = hitR * hitR
        var best: CubeDanceNode?
        var bestDistSq = Double.infinity
        for n in nodes {
            let p = position(for: n, width: width, height: height, padding: padding)
            let dx = x - p.x, dy = y - p.y
            let dSq = dx * dx + dy * dy
            if dSq <= hitRSq && dSq < bestDistSq {
                bestDistSq = dSq
                best = n
            }
        }
        return best
    }
}

/// Saved configuration for the Cube Dance instrument.
public struct CubeDanceSettings: Codable, Equatable, Sendable {
    public var baseOctave: Int = 4
    public var smoothVoiceLeading: Bool = true
    public var latchMode: Bool = false
    public var showAnnotations: Bool = true
    public var voice: SynthVoiceKind = .handpan
    public var output: HandpanOutput = .builtIn
    public var channel: Int = 0

    public init() {}

    public static let defaultsKey = "phoneCubeDance.v1"

    public static func load(_ defaults: UserDefaults = .standard) -> CubeDanceSettings {
        guard let d = defaults.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(CubeDanceSettings.self, from: d) else { return CubeDanceSettings() }
        return s
    }

    public func save(_ defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.defaultsKey) }
    }
}

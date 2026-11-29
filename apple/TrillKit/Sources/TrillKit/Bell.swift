// SPDX-License-Identifier: GPL-3.0-only
//
// Bell (firmware mode 4): the app side of the one playable instrument. The
// firmware decides what plays (crates/instrument-events/src/bell.rs); this
// mirrors its selection so the screen shows the note a strike will play.
// Keep the constants equal to the Rust ones (tests check the same numbers).

import Foundation

public enum Bell {
    /// Notes in the instrument (scale steps from the base note).
    public static let zones = 5
    /// Width of one note zone in roll, degrees.
    public static let zoneDeg = 14.0
    /// How far past a zone edge roll must go before the note changes.
    public static let hysteresisDeg = 3.0
    /// Above this |pitch| the selection holds.
    public static let pitchHoldDeg = 50.0
    /// |Roll| beyond which the board is face down (muted).
    public static let muteOnDeg = 120.0
    /// |Roll| below which a muted board plays again.
    public static let muteOffDeg = 60.0
    /// Peak above the threshold (g) that gives velocity 127 (`tap_full_g`).
    public static let fullG = 3.0
    /// Velocity bands used by the usability test (soft / medium / hard).
    public static let softBelow = 60
    public static let hardAbove = 95

    /// Keys offered on the Bell screen: base notes C4 to B4.
    public static let keys: [Int] = Array(60...71)

    /// Zone for `roll` from scratch (nearest centre, end zones open-ended).
    public static func zone(roll: Double) -> Int {
        let k = (roll / zoneDeg + Double(zones / 2)).rounded()
        return Int(max(0, min(Double(zones - 1), k)))
    }

    /// Roll range of zone `z`; the outer zones are open-ended.
    public static func edges(_ z: Int) -> (lower: Double, upper: Double) {
        let c = Double(z - zones / 2) * zoneDeg
        return (z == 0 ? -.infinity : c - zoneDeg / 2, z >= zones - 1 ? .infinity : c + zoneDeg / 2)
    }

    /// Centre of zone `z`, degrees.
    public static func centre(_ z: Int) -> Double { Double(z - zones / 2) * zoneDeg }

    /// MIDI note of zone `z` for `config` (base note + scale step).
    public static func note(zone z: Int, config: DeviceConfig) -> Int {
        let scale = ScaleKind(rawValue: config[.scale]) ?? .pentatonic
        return max(0, min(127, config[.baseNote] + scale.offset(z)))
    }

    /// The five notes of `config`, lowest first.
    public static func notes(_ config: DeviceConfig) -> [Int] { (0..<zones).map { note(zone: $0, config: config) } }

    /// Velocity band: 0 soft, 1 medium, 2 hard.
    public static func band(velocity: Int) -> Int { velocity < softBelow ? 0 : velocity > hardAbove ? 2 : 1 }
}

/// Follows telemetry the way the firmware selects: hysteresis at zone edges,
/// selection held past `pitchHoldDeg`, face-down mute.
public struct BellTracker: Equatable, Sendable {
    public private(set) var zone: Int?
    public private(set) var muted = false

    public init() {}

    /// Feed one orientation. `roll` and `pitch` are relative to the level the
    /// player set; `rawRoll` is the board's own roll (face-down detection).
    public mutating func update(roll: Double, pitch: Double, rawRoll: Double) {
        let down = abs(rawRoll)
        if !muted, down > Bell.muteOnDeg {
            muted = true
        } else if muted, down < Bell.muteOffDeg {
            muted = false
        }
        guard !muted else { return }
        if abs(pitch) > Bell.pitchHoldDeg, zone != nil { return }
        if let z = zone {
            let e = Bell.edges(z)
            if roll >= e.lower - Bell.hysteresisDeg, roll <= e.upper + Bell.hysteresisDeg { return }
        }
        zone = Bell.zone(roll: roll)
    }

    public mutating func reset() { self = BellTracker() }
}

/// Scores the 10-minute usability test from the board's own note-ons.
public struct BellScore: Equatable, Sendable {
    public private(set) var strikes = 0
    public private(set) var velocities: [Int] = []
    public private(set) var lastNote: Int?
    public private(set) var lastVelocity: Int?
    public private(set) var lastTime: Double?
    /// Note-ons closer than this to the previous one (likely double triggers).
    public static let doubleWindow = 0.06
    public private(set) var doubles = 0

    public init() {}

    public mutating func noteOn(note: Int, velocity: Int, time: Double) {
        if let t = lastTime, time - t < Self.doubleWindow { doubles += 1 }
        strikes += 1
        velocities.append(velocity)
        if velocities.count > 64 { velocities.removeFirst(velocities.count - 64) }
        lastNote = note
        lastVelocity = velocity
        lastTime = time
    }

    public mutating func reset() { self = BellScore() }
}

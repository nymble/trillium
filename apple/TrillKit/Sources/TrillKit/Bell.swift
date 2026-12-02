// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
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
    /// Note-ons closer than this to the previous one (likely double
    /// triggers: a rebound arrives 80–250 ms after the strike).
    public static let doubleWindow = 0.15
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

/// What the Bell screen shows, reduced to the resolution it draws (whole
/// degrees, 40 meter steps) so identical states can be skipped.
public struct BellDisplayState: Equatable, Sendable {
    public var zone: Int?
    public var muted = false
    /// Roll from level, whole degrees; nil without motion data.
    public var roll: Int?
    /// Live push against the meter scale, 0...BellFollower.pushSteps.
    public var push = 0

    public init() {}
}

/// Follows telemetry for the Bell screen: the level the player set, the
/// firmware-style tracker, and the reduced display state. `update` returns
/// true only when what is drawn changes, so the screen redraws on change
/// instead of on every frame.
public struct BellFollower: Sendable {
    public static let pushSteps = 40
    public private(set) var levelPitch = 0.0
    public private(set) var levelRoll = 0.0
    public private(set) var tracker = BellTracker()
    public private(set) var state = BellDisplayState()

    public init() {}

    public mutating func setLevel(pitch: Double, roll: Double) {
        levelPitch = pitch
        levelRoll = roll
        tracker.reset()
    }

    public mutating func reset() { self = BellFollower() }

    /// One frame: board pitch/roll (degrees), acceleration (g), threshold (cg).
    @discardableResult
    public mutating func update(pitch: Double, roll rawRoll: Double, accel: [Double], thresholdCg: Int) -> Bool {
        var roll = rawRoll - levelRoll
        if roll > 180 { roll -= 360 } else if roll < -180 { roll += 360 }
        tracker.update(roll: roll, pitch: pitch - levelPitch, rawRoll: rawRoll)
        var next = BellDisplayState()
        next.zone = tracker.zone
        next.muted = tracker.muted
        next.roll = Int(roll.rounded())
        let mag = accel.count == 3 ? (accel[0] * accel[0] + accel[1] * accel[1] + accel[2] * accel[2]).squareRoot() : 1
        let full = Double(thresholdCg) / 100 + Bell.fullG
        let x = max(0, min(1, (mag - 1) / max(0.1, full)))
        next.push = Int((x * Double(Self.pushSteps)).rounded())
        guard next != state else { return false }
        state = next
        return true
    }

    /// Motion data stopped (or is invalid).
    @discardableResult
    public mutating func noMotion() -> Bool {
        guard state.roll != nil || state.push != 0 else { return false }
        state.roll = nil
        state.push = 0
        return true
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Phone sensors instrument (experimental, docs/instrument-router.md): the
// phone's own motion and touch turned into MIDI for the instrument router
// (source "Phone sensors"). It plays like the board's Bell: roll picks one
// of five notes, a shake or tap of the phone strikes it, one note at a time.
// Tilt can also send two controllers, and a touch pad plays notes directly.
//
// Pure logic, fed with Core Motion values by the app (tested on Linux with
// synthetic traces). Not thread-safe: the app calls it from one queue.

import Foundation

/// The phone sensors configuration, saved on this device.
public struct PhoneMotionSettings: Codable, Equatable, Sendable {
    /// Lowest note (scale step 0), MIDI number.
    public var baseNote = 60
    /// 0…15
    public var channel = 0
    /// Strikes from shaking or tapping the phone.
    public var strikes = true
    /// Shake strength (user acceleration, g) that starts a strike.
    public var thresholdG = 0.6
    /// How long a struck note lasts before its note-off, seconds.
    public var noteSeconds = 0.6
    /// Velocity at the threshold; 127 at threshold + `fullG`.
    public var minVelocity = 20
    public var fullG = 2.0
    /// Pitch and roll as controllers (CC1 and CC74).
    public var tiltControllers = true
    public var pitchCC = 1
    public var rollCC = 74

    public init() {}

    public static let defaultsKey = "phoneSensors.v1"

    public static func load(_ defaults: UserDefaults = .standard) -> PhoneMotionSettings {
        guard let d = defaults.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(PhoneMotionSettings.self, from: d) else { return PhoneMotionSettings() }
        return s
    }

    public func save(_ defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.defaultsKey) }
    }
}

/// What the screen draws.
public struct PhoneMotionState: Equatable, Sendable {
    public var pitchDeg = 0.0
    public var rollDeg = 0.0
    /// Shake strength now (g).
    public var shakeG = 0.0
    /// Selected zone 0…4.
    public var zone = 2
    public var lastNote: Int?
    public var lastVelocity: Int?
    public var strikes = 0
    public var sounding = false
    public var pitchValue: Int?
    public var rollValue: Int?
    public init() {}
}

public struct PhoneMotionInstrument {
    /// Notes in the instrument, like Bell.
    public static let zones = 5
    /// Major pentatonic steps from the base note (C D E G A from C).
    public static let steps = [0, 2, 4, 7, 9]
    /// Zone width and hysteresis in roll, degrees (Bell's values).
    public static let zoneDeg = 14.0
    public static let hysteresisDeg = 3.0
    /// Longest wait for the strike's peak after the onset.
    public static let peakWindow = 0.02
    /// Shortest time between two strikes.
    public static let minInterval = 0.12
    /// Tilt range mapped to 0…127, degrees either side of level.
    public static let tiltRangeDeg = 60.0
    /// Controllers are sent at most this often each.
    public static let controllerInterval = 1.0 / 60

    public var settings: PhoneMotionSettings
    public private(set) var state = PhoneMotionState()

    private var armed = true
    private var onsetTime: Double?
    private var onsetZone = 2
    private var peak = 0.0
    private var lastStrikeTime = -Double.infinity
    private var sounding: (note: Int, offAt: Double)?
    private var touchNote: Int?
    private var lastSent: [Int: (value: Int, time: Double)] = [:]

    public init(settings: PhoneMotionSettings = PhoneMotionSettings()) {
        self.settings = settings
    }

    public func note(zone z: Int) -> Int {
        max(0, min(127, settings.baseNote + Self.steps[max(0, min(Self.zones - 1, z))]))
    }

    /// One Core Motion sample: attitude pitch and roll (radians), user
    /// acceleration (g, gravity removed) and time (seconds). Returns the MIDI to send.
    public mutating func motion(pitch: Double, roll: Double, userAccel: (Double, Double, Double), time t: Double) -> [[UInt8]] {
        var out: [[UInt8]] = []
        let ch = UInt8(max(0, min(15, settings.channel)))
        state.pitchDeg = pitch * 180 / .pi
        state.rollDeg = roll * 180 / .pi
        state.zone = Self.select(roll: state.rollDeg, current: state.zone)
        let g = (userAccel.0 * userAccel.0 + userAccel.1 * userAccel.1 + userAccel.2 * userAccel.2).squareRoot()
        state.shakeG = g

        // Note length.
        if let s = sounding, t >= s.offAt {
            out.append([0x80 | ch, UInt8(s.note), 0])
            sounding = nil
        }

        if settings.strikes {
            let thr = max(0.05, settings.thresholdG)
            if let t0 = onsetTime {
                peak = max(peak, g)
                if t - t0 >= Self.peakWindow || g < peak / 2 {
                    out += strike(peak: peak, zone: onsetZone, time: t, ch: ch)
                    onsetTime = nil
                    armed = false
                }
            } else if armed, g >= thr, t - lastStrikeTime >= Self.minInterval {
                // The note is the one selected at the onset, before the
                // strike's own movement can change it.
                onsetTime = t
                onsetZone = state.zone
                peak = g
            } else if !armed, g < thr * 0.5, t - lastStrikeTime >= Self.minInterval {
                armed = true
            }
        }

        if settings.tiltControllers {
            let p = Self.controllerValue(deg: state.pitchDeg)
            let r = Self.controllerValue(deg: state.rollDeg)
            state.pitchValue = p
            state.rollValue = r
            if let m = controller(settings.pitchCC, p, t, ch) { out.append(m) }
            if let m = controller(settings.rollCC, r, t, ch) { out.append(m) }
        }
        state.sounding = sounding != nil || touchNote != nil
        return out
    }

    /// A finger on the touch pad: x (0 left … 1 right) picks the note, y
    /// (0 top … 1 bottom) the velocity, loudest at the top.
    public mutating func touchDown(x: Double, y: Double) -> [[UInt8]] {
        let ch = UInt8(max(0, min(15, settings.channel)))
        var out = endSounding(ch)
        let z = max(0, min(Self.zones - 1, Int(x * Double(Self.zones))))
        let n = note(zone: z)
        let v = max(1, min(127, Int(((1 - max(0, min(1, y))) * 107 + 20).rounded())))
        out.append([0x90 | ch, UInt8(n), UInt8(v)])
        touchNote = n
        state.lastNote = n
        state.lastVelocity = v
        state.sounding = true
        return out
    }

    public mutating func touchUp() -> [[UInt8]] {
        let ch = UInt8(max(0, min(15, settings.channel)))
        guard let n = touchNote else { return [] }
        touchNote = nil
        state.sounding = sounding != nil
        return [[0x80 | ch, UInt8(n), 0]]
    }

    /// End everything (screen closed, settings changed).
    public mutating func stop() -> [[UInt8]] {
        let ch = UInt8(max(0, min(15, settings.channel)))
        let out = endSounding(ch)
        onsetTime = nil
        armed = true
        lastSent = [:]
        state.sounding = false
        return out
    }

    // MARK: Pieces

    /// Zone from roll with hysteresis, like Bell: the middle zone is centred
    /// on level, end zones are open-ended.
    public static func select(roll: Double, current: Int) -> Int {
        let raw = Int((roll / zoneDeg + Double(zones / 2)).rounded())
        let z = max(0, min(zones - 1, raw))
        guard z != current else { return current }
        let c = Double(current - zones / 2) * zoneDeg
        let lower = current == 0 ? -Double.infinity : c - zoneDeg / 2 - hysteresisDeg
        let upper = current >= zones - 1 ? Double.infinity : c + zoneDeg / 2 + hysteresisDeg
        return (roll < lower || roll > upper) ? z : current
    }

    /// −range…+range degrees to 0…127 (64 at level).
    public static func controllerValue(deg: Double) -> Int {
        let x = (deg / tiltRangeDeg + 1) / 2
        return max(0, min(127, Int((x * 127).rounded())))
    }

    public func velocity(peak: Double) -> Int {
        let thr = max(0.05, settings.thresholdG)
        let x = max(0, min(1, (peak - thr) / max(0.1, settings.fullG)))
        let lo = Double(max(1, min(127, settings.minVelocity)))
        return max(1, min(127, Int((lo + (127 - lo) * pow(x, 0.6)).rounded())))
    }

    private mutating func strike(peak: Double, zone: Int, time t: Double, ch: UInt8) -> [[UInt8]] {
        var out = endSounding(ch)
        let n = note(zone: zone)
        let v = velocity(peak: peak)
        out.append([0x90 | ch, UInt8(n), UInt8(v)])
        sounding = (n, t + max(0.05, settings.noteSeconds))
        lastStrikeTime = t
        state.strikes += 1
        state.lastNote = n
        state.lastVelocity = v
        return out
    }

    /// One note at a time: whatever sounds ends before a new note.
    private mutating func endSounding(_ ch: UInt8) -> [[UInt8]] {
        var out: [[UInt8]] = []
        if let s = sounding { out.append([0x80 | ch, UInt8(s.note), 0]); sounding = nil }
        if let n = touchNote { out.append([0x80 | ch, UInt8(n), 0]); touchNote = nil }
        return out
    }

    private mutating func controller(_ cc: Int, _ value: Int, _ t: Double, _ ch: UInt8) -> [UInt8]? {
        guard (0...119).contains(cc) else { return nil }
        if let last = lastSent[cc], last.value == value || t - last.time < Self.controllerInterval { return nil }
        lastSent[cc] = (value, t)
        return [0xB0 | ch, UInt8(cc), UInt8(value)]
    }
}

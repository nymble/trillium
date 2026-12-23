// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// The phone Handpan instrument (docs/CHARTER.md: the phone is a sensor with
// a touch pad): pad layout and hit-testing on a round disc, velocity from
// touch, tilt as expression, body taps from the accelerometer, and the MIDI
// each gesture makes. The app draws the disc and plays the messages on the
// built-in HandpanVoice, MIDI out, or both. No Apple framework: tested on
// Linux too.

import Foundation

/// Where the phone Handpan plays.
public enum HandpanOutput: String, Codable, CaseIterable, Sendable {
    /// The built-in voice on this device (the default: plays with no setup).
    case builtIn
    /// MIDI out only, through the instrument router ("Trillium Instrument" and direct sends).
    case midi
    /// Both at once.
    case both

    public var playsBuiltIn: Bool { self != .midi }
    public var sendsMIDI: Bool { self != .builtIn }

    /// Menu title; device is "iPhone", "iPad" or "Mac".
    public func title(device: String) -> String {
        switch self {
        case .builtIn: return "This \(device)"
        case .midi: return "MIDI out"
        case .both: return "This \(device) and MIDI out"
        }
    }
}

/// One playing area: the central ding or a tone field.
public enum HandpanPad: Hashable, Sendable {
    case ding
    /// Tone field by index, low to high as published.
    case tone(Int)
}

/// Where a pad sits on the disc, in unit coordinates: centre (0, 0), disc
/// radius 1, x to the right, y down (screen coordinates).
public struct HandpanPadPlace: Identifiable, Equatable, Sendable {
    public var id: HandpanPad { pad }
    public let pad: HandpanPad
    public let note: SpelledNote
    public let x: Double
    public let y: Double
    public let radius: Double
}

/// Saved choices for the phone Handpan.
public struct PhoneHandpanSettings: Codable, Equatable, Sendable {
    public static let defaultsKey = "phoneHandpan.v2"
    /// Earlier saves (tilt on by default); read once and carried over with the new defaults.
    static let legacyDefaultsKey = "phoneHandpan.v1"

    public var scaleID: String
    public var dingMIDI: Int
    public var output: HandpanOutput
    /// Tilt shapes brightness and ring time. Off by default.
    public var tilt: Bool
    /// Tapping the phone's body plays an accent on the ding.
    public var bodyTaps: Bool
    /// Strike haptics (iPhone).
    public var haptics: Bool
    /// MIDI channel, 0…15.
    public var channel: Int
    /// Mirror the tone fields left to right (the earlier layout).
    public var flipped: Bool
    /// Holding a field, then moving the finger up or down, stretches its pitch.
    public var holdStretch: Bool

    public init(scaleID: String = HandpanScale.all[0].id, dingMIDI: Int? = nil, output: HandpanOutput = .builtIn,
                tilt: Bool = false, bodyTaps: Bool = true, haptics: Bool = true, channel: Int = 0,
                flipped: Bool = false, holdStretch: Bool = false) {
        self.scaleID = scaleID
        self.dingMIDI = dingMIDI ?? (HandpanScale.named(scaleID) ?? HandpanScale.all[0]).ding.midi
        self.output = output
        self.tilt = tilt
        self.bodyTaps = bodyTaps
        self.haptics = haptics
        self.channel = max(0, min(15, channel))
        self.flipped = flipped
        self.holdStretch = holdStretch
    }

    private enum CodingKeys: String, CodingKey {
        case scaleID, dingMIDI, output, tilt, bodyTaps, haptics, channel, flipped, holdStretch
    }

    /// Missing keys take their defaults, so saves from earlier versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PhoneHandpanSettings()
        self.init(scaleID: try c.decodeIfPresent(String.self, forKey: .scaleID) ?? d.scaleID,
                  dingMIDI: try c.decodeIfPresent(Int.self, forKey: .dingMIDI),
                  output: try c.decodeIfPresent(HandpanOutput.self, forKey: .output) ?? d.output,
                  tilt: try c.decodeIfPresent(Bool.self, forKey: .tilt) ?? d.tilt,
                  bodyTaps: try c.decodeIfPresent(Bool.self, forKey: .bodyTaps) ?? d.bodyTaps,
                  haptics: try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? d.haptics,
                  channel: try c.decodeIfPresent(Int.self, forKey: .channel) ?? d.channel,
                  flipped: try c.decodeIfPresent(Bool.self, forKey: .flipped) ?? d.flipped,
                  holdStretch: try c.decodeIfPresent(Bool.self, forKey: .holdStretch) ?? d.holdStretch)
    }

    public var scale: HandpanScale { HandpanScale.named(scaleID) ?? HandpanScale.all[0] }

    /// Choose a scale at the root it is usually sold in.
    public mutating func select(scale id: String) {
        guard let s = HandpanScale.named(id) else { return }
        scaleID = s.id
        dingMIDI = s.ding.midi
    }

    public var title: String { scale.title(dingMIDI: dingMIDI) }

    public static func load(defaults: UserDefaults = .standard) -> PhoneHandpanSettings {
        if let d = defaults.data(forKey: defaultsKey),
           let s = try? JSONDecoder().decode(PhoneHandpanSettings.self, from: d) { return s }
        // Carry over an earlier save: keep the scale, ding, output and channels,
        // and take the new defaults for tilt (now off), layout and hold and stretch.
        if let d = defaults.data(forKey: legacyDefaultsKey),
           let old = try? JSONDecoder().decode(PhoneHandpanSettings.self, from: d) {
            return PhoneHandpanSettings(scaleID: old.scaleID, dingMIDI: old.dingMIDI, output: old.output,
                                        bodyTaps: old.bodyTaps, haptics: old.haptics, channel: old.channel)
        }
        return PhoneHandpanSettings()
    }

    public func save(defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.defaultsKey) }
    }
}

/// Layout, hit-testing and MIDI for the phone Handpan.
public struct PhoneHandpan: Equatable, Sendable {
    /// Ding radius (the disc is 1).
    public static let dingRadius = 0.30
    /// Tone fields sit on this ring.
    public static let ringRadius = 0.68

    public private(set) var settings: PhoneHandpanSettings
    public private(set) var places: [HandpanPadPlace] = []

    public init(settings: PhoneHandpanSettings = PhoneHandpanSettings()) {
        self.settings = settings
        layout()
    }

    public mutating func update(_ s: PhoneHandpanSettings) {
        guard s != settings else { return }
        settings = s
        layout()
    }

    public var ding: SpelledNote { SpelledNote.ding(midi: settings.dingMIDI) }
    public var toneFields: [SpelledNote] { settings.scale.toneFields(dingMIDI: settings.dingMIDI) }

    /// Angle of tone field k of n, degrees clockwise from the top: like a
    /// handpan seen from above with the player at the bottom, the lowest at
    /// the bottom, then alternating left and right up to the top, as makers
    /// number the fields (field 1, the lowest, at the bottom; field 2 to its
    /// left). `flipped` mirrors it left to right.
    public static func angle(field k: Int, of n: Int, flipped: Bool = false) -> Double {
        let step = 360 / Double(max(n, 1))
        let j = Double((k + 1) / 2)
        let oddOnLeft = k % 2 == 1
        let left = flipped ? !oddOnLeft : oddOnLeft
        let a = left ? 180 + j * step : 180 - j * step
        return (a.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
    }

    private mutating func layout() {
        let fields = toneFields
        let n = fields.count
        let r = min(0.24, Self.ringRadius * sin(Double.pi / Double(max(n, 2))) * 0.92)
        var out = [HandpanPadPlace(pad: .ding, note: ding, x: 0, y: 0, radius: Self.dingRadius)]
        for (k, note) in fields.enumerated() {
            let a = Self.angle(field: k, of: n, flipped: settings.flipped) * .pi / 180
            out.append(HandpanPadPlace(pad: .tone(k), note: note,
                                       x: Self.ringRadius * sin(a), y: -Self.ringRadius * cos(a), radius: r))
        }
        places = out
    }

    /// The pad under a touch at unit coordinates, or nil outside the disc.
    /// Generous on purpose: anywhere on the ding plays the ding, and anywhere
    /// else on the disc plays the nearest tone field.
    public func pad(atX x: Double, y: Double) -> HandpanPad? {
        let d = (x * x + y * y).squareRoot()
        guard d <= 1.04 else { return nil }
        if d <= Self.dingRadius { return .ding }
        var best: HandpanPadPlace?
        var bestD = Double.infinity
        for p in places where p.pad != .ding {
            let dd = (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)
            if dd < bestD { bestD = dd; best = p }
        }
        return best?.pad ?? .ding
    }

    /// The pad under a point in a square view of the given side (points, y down).
    public func pad(atPoint px: Double, _ py: Double, size: Double) -> HandpanPad? {
        guard size > 0 else { return nil }
        let h = size / 2
        return pad(atX: (px - h) / h, y: (py - h) / h)
    }

    public func place(_ pad: HandpanPad) -> HandpanPadPlace? { places.first { $0.pad == pad } }

    public func note(_ pad: HandpanPad) -> SpelledNote {
        place(pad)?.note ?? ding
    }

    /// Velocity from touch pressure 0…1 (force, or contact size when the
    /// screen has no force sensing); nil means unknown (a firm, even tap).
    public static func velocity(pressure: Double?) -> UInt8 {
        let p = max(0, min(1, pressure ?? 0.6))
        return UInt8(max(1, min(127, (40 + 87 * pow(p, 0.8)).rounded())))
    }

    public func noteOn(_ pad: HandpanPad, velocity: UInt8) -> [UInt8] {
        [0x90 | UInt8(settings.channel & 0x0F), UInt8(max(0, min(127, note(pad).midi))), max(1, min(127, velocity))]
    }

    public func noteOff(_ pad: HandpanPad) -> [UInt8] {
        [0x80 | UInt8(settings.channel & 0x0F), UInt8(max(0, min(127, note(pad).midi))), 0]
    }

    /// Tilt as expression: pitch (radians, positive with the top edge tipped
    /// away) brightens the tone (CC74), roll lengthens or shortens the ring
    /// (CC72). Subtle: ±45° spans most of the range, level is the middle.
    public static func expression(pitch: Double, roll: Double) -> (brightness: UInt8, ring: UInt8) {
        func map(_ a: Double, _ span: Double) -> UInt8 {
            let v = 64 + max(-1, min(1, a / (Double.pi / 4))) * span
            return UInt8(max(0, min(127, v.rounded())))
        }
        return (map(pitch, 56), map(roll, 44))
    }

    public func expressionMessages(pitch: Double, roll: Double) -> [[UInt8]] {
        let e = Self.expression(pitch: pitch, roll: roll)
        let ch = UInt8(settings.channel & 0x0F)
        return [[0xB0 | ch, 74, e.brightness], [0xB0 | ch, 72, e.ring]]
    }

    /// Pitch bend on the channel, in semitones, assuming the usual ±2 semitone range.
    public func pitchBend(semitones: Double) -> [UInt8] {
        let n = max(-1, min(1, semitones / HandpanStretch.rangeSemitones))
        let v = max(0, min(16383, Int((8192 + n * 8191).rounded())))
        return [0xE0 | UInt8(settings.channel & 0x0F), UInt8(v & 0x7F), UInt8(v >> 7)]
    }

    /// Notes off on the channel (All Notes Off, All Sound Off), for leaving the instrument.
    public func allOff() -> [[UInt8]] {
        let ch = UInt8(settings.channel & 0x0F)
        return [[0xB0 | ch, 123, 0], [0xB0 | ch, 120, 0]]
    }
}

/// Body taps: a downward strike of the phone (along gravity) plays once at
/// its peak, then nothing until the motion settles back below half the
/// threshold (re-arm) and a refractory time has passed. The upward rebound
/// of a shake points against gravity, so it never plays: one shake, one
/// strike. Nothing plays shortly after a screen touch (a finger on the
/// glass shakes the phone too).
public struct ImpactDetector: Equatable, Sendable {
    public var thresholdG: Double
    public var refractory: Double
    public var touchQuiet: Double
    /// Re-arm once the downward acceleration falls below this share of the threshold.
    public var rearmFraction: Double
    private var lastHit = -Double.infinity
    private var lastTouch = -Double.infinity
    private var armed = true
    /// Watching a downward rise for its peak.
    private var tracking = false
    private var peak = 0.0
    private var previous = 0.0

    public init(thresholdG: Double = 0.9, refractory: Double = 0.2, touchQuiet: Double = 0.15, rearmFraction: Double = 0.5) {
        self.thresholdG = thresholdG; self.refractory = refractory; self.touchQuiet = touchQuiet
        self.rearmFraction = rearmFraction
    }

    public mutating func touched(at t: Double) { lastTouch = t }

    /// One sample at time t (seconds): user acceleration (g, gravity removed)
    /// and the gravity vector from the same motion update, any consistent
    /// frame and sign. Returns a velocity when a downward strike peaks.
    public mutating func sample(x: Double, y: Double, z: Double,
                                gravityX gx: Double, gravityY gy: Double, gravityZ gz: Double,
                                at t: Double) -> UInt8? {
        let gm = (gx * gx + gy * gy + gz * gz).squareRoot()
        // Positive when the phone accelerates downward.
        let down = gm > 0.2 ? (x * gx + y * gy + z * gz) / gm : 0
        defer { previous = down }

        if !armed {
            tracking = false
            if down < thresholdG * rearmFraction { armed = true }
            return nil
        }
        guard t - lastTouch >= touchQuiet else { tracking = false; return nil }

        if !tracking {
            if down >= thresholdG, down >= previous, t - lastHit >= refractory {
                tracking = true
                peak = down
            }
            return nil
        }
        if down > peak { peak = down; return nil }
        guard down < previous else { return nil }
        // The peak just passed: strike with the velocity of the peak.
        tracking = false
        armed = false
        lastHit = t
        let over = min(1, (peak - thresholdG) / (thresholdG * 2))
        return UInt8((70 + 57 * over).rounded())
    }
}

/// Hold and stretch: after a field is held for `holdSeconds`, moving the
/// finger up or down bends that note's pitch, up to `rangeSemitones` each
/// way over `fullPoints`.
public enum HandpanStretch {
    public static let holdSeconds = 0.25
    public static let fullPoints = 80.0
    public static let rangeSemitones = 2.0

    /// Semitones for a vertical move of `dy` points (positive down, so up raises the pitch).
    public static func semitones(dy: Double) -> Double {
        let n = max(-1, min(1, -dy / fullPoints))
        return n * rangeSemitones
    }
}

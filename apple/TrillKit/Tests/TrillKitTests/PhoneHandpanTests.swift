// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class PhoneHandpanTests: XCTestCase {
    func testCentreIsTheDing() {
        let h = PhoneHandpan()
        XCTAssertEqual(h.pad(atX: 0, y: 0), .ding)
        XCTAssertEqual(h.pad(atX: 0.2, y: -0.1), .ding)
        XCTAssertEqual(h.note(.ding).midi, HandpanScale.all[0].ding.midi)
    }

    func testEveryToneFieldIsHitAtItsCentre() {
        for scale in HandpanScale.all {
            let h = PhoneHandpan(settings: PhoneHandpanSettings(scaleID: scale.id))
            XCTAssertEqual(h.places.count, scale.toneFields.count + 1, scale.id)
            for p in h.places where p.pad != .ding {
                XCTAssertEqual(h.pad(atX: p.x, y: p.y), p.pad, "\(scale.id) \(p.pad)")
                XCTAssertGreaterThan((p.x * p.x + p.y * p.y).squareRoot() - p.radius, PhoneHandpan.dingRadius - 0.01)
            }
        }
    }

    func testLowestFieldAtTheBottomThenAlternating() {
        XCTAssertEqual(PhoneHandpan.angle(field: 0, of: 8), 180)
        // Odd fields (2, 4, …) sit on the player's left by default.
        XCTAssertEqual(PhoneHandpan.angle(field: 1, of: 8), 225)
        XCTAssertEqual(PhoneHandpan.angle(field: 2, of: 8), 135)
        XCTAssertEqual(PhoneHandpan.angle(field: 7, of: 8), 0)
        for n in [8, 9] {
            XCTAssertEqual(Set((0..<n).map { PhoneHandpan.angle(field: $0, of: n) }).count, n)
        }
        let h = PhoneHandpan()
        XCTAssertEqual(h.pad(atX: 0, y: 0.7), .tone(0))
        XCTAssertEqual(h.note(.tone(0)).midi, HandpanScale.all[0].toneFields[0].midi)
    }

    func testOutsideTheDiscPlaysNothing() {
        let h = PhoneHandpan()
        XCTAssertNil(h.pad(atX: 0.9, y: 0.9))
        XCTAssertNil(h.pad(atPoint: 0, 0, size: 300))
        XCTAssertEqual(h.pad(atPoint: 150, 150, size: 300), .ding)
    }

    func testScaleSelectionMovesTheNotes() {
        var s = PhoneHandpanSettings()
        s.select(scale: "hijaz")
        let h = PhoneHandpan(settings: s)
        XCTAssertEqual(h.ding.midi, HandpanScale.named("hijaz")!.ding.midi)
        XCTAssertEqual(h.toneFields.map(\.midi), HandpanScale.named("hijaz")!.toneFields.map(\.midi))
        XCTAssertEqual(s.title, "A Hijaz 9")
        s.select(scale: "no-such-scale")
        XCTAssertEqual(s.scaleID, "hijaz")
        var t = s
        t.dingMIDI = HandpanScale.named("hijaz")!.ding.midi + 2
        var h2 = h
        h2.update(t)
        XCTAssertEqual(h2.ding.midi, h.ding.midi + 2)
        XCTAssertEqual(h2.toneFields.map(\.midi), h.toneFields.map { $0.midi + 2 })
    }

    func testVelocityMapping() {
        XCTAssertEqual(PhoneHandpan.velocity(pressure: 0), 40)
        XCTAssertEqual(PhoneHandpan.velocity(pressure: 1), 127)
        XCTAssertEqual(PhoneHandpan.velocity(pressure: 5), 127)
        let unknown = PhoneHandpan.velocity(pressure: nil)
        XCTAssertTrue((80...105).contains(unknown))
        XCTAssertLessThan(PhoneHandpan.velocity(pressure: 0.3), PhoneHandpan.velocity(pressure: 0.7))
    }

    func testMIDIMessages() {
        var s = PhoneHandpanSettings()
        s.channel = 2
        let h = PhoneHandpan(settings: s)
        let ding = UInt8(h.ding.midi)
        XCTAssertEqual(h.noteOn(.ding, velocity: 100), [0x92, ding, 100])
        XCTAssertEqual(h.noteOn(.ding, velocity: 0), [0x92, ding, 1])
        XCTAssertEqual(h.noteOff(.ding), [0x82, ding, 0])
        XCTAssertEqual(h.allOff(), [[0xB2, 123, 0], [0xB2, 120, 0]])
    }

    func testTiltExpressionIsCentredAndBounded() {
        let level = PhoneHandpan.expression(pitch: 0, roll: 0)
        XCTAssertEqual(level.brightness, 64)
        XCTAssertEqual(level.ring, 64)
        let up = PhoneHandpan.expression(pitch: 2, roll: 2)
        let down = PhoneHandpan.expression(pitch: -2, roll: -2)
        XCTAssertEqual(up.brightness, 120)
        XCTAssertEqual(down.brightness, 8)
        XCTAssertGreaterThan(up.ring, level.ring)
        XCTAssertLessThan(down.ring, level.ring)
    }

    /// x of each tone field; negative is the player's left.
    private func xs(_ h: PhoneHandpan) -> [Double] {
        h.places.compactMap { p in if case .tone = p.pad { return p.x } else { return nil } }
    }

    func testDefaultLayoutPutsFieldTwoOnTheLeftAndFlipMirrorsIt() {
        var s = PhoneHandpanSettings(scaleID: "kurd")
        XCTAssertEqual(s.title, "D Kurd 9")
        let h = PhoneHandpan(settings: s)
        let notes = h.toneFields.map(\.pitchName)
        let x = xs(h)
        // D Kurd 9 tone fields: A3 Bb3 C4 D4 E4 F4 G4 A4. D4 is field 4 (index 3), E4 field 5 (index 4).
        XCTAssertEqual(notes[3], "D")
        XCTAssertEqual(notes[4], "E")
        XCTAssertLessThan(x[1], 0, "field 2 on the left")
        XCTAssertLessThan(x[3], 0, "D4 on the left")
        XCTAssertGreaterThan(x[4], 0, "E4 on the right")
        XCTAssertEqual(x[0], 0, accuracy: 1e-9, "lowest field at the bottom")

        s.flipped = true
        let f = PhoneHandpan(settings: s)
        let fx = xs(f)
        for k in x.indices { XCTAssertEqual(fx[k], -x[k], accuracy: 1e-9, "field \(k)") }
        XCTAssertGreaterThan(fx[3], 0, "flipped: D4 on the right")
        XCTAssertLessThan(fx[4], 0, "flipped: E4 on the left")
        // Hit-testing follows the drawn layout in both.
        for p in h.places { XCTAssertEqual(h.pad(atX: p.x, y: p.y), p.pad) }
        for p in f.places { XCTAssertEqual(f.pad(atX: p.x, y: p.y), p.pad) }
    }

    /// Feed a waveform of downward acceleration (positive = down) at 100 Hz,
    /// with gravity pointing down the device's −y axis (upright portrait).
    private func hits(_ d: inout ImpactDetector, _ down: [Double], from t0: Double = 0) -> [(Double, UInt8)] {
        var out: [(Double, UInt8)] = []
        for (i, v) in down.enumerated() {
            let t = t0 + Double(i) * 0.01
            if let vel = d.sample(x: 0, y: -v, z: 0, gravityX: 0, gravityY: -1, gravityZ: 0, at: t) {
                out.append((t, vel))
            }
        }
        return out
    }

    func testDownThenUpShakeStrikesOnce() {
        var d = ImpactDetector()
        // Downward strike, rebound upward (larger), settle: one shake.
        let shake: [Double] = [0, 0.1, 0.6, 1.3, 1.6, 1.2, 0.4, -0.3, -1.2, -1.9, -1.5, -0.6, -0.1, 0.1, 0, 0]
        let h = hits(&d, shake)
        XCTAssertEqual(h.count, 1, "the upward rebound must not strike")
        // Fires at the peak of the downward strike (sample 5, when it starts to fall).
        XCTAssertEqual(h.first?.0 ?? -1, 0.05, accuracy: 1e-9)
    }

    func testSecondDownbeatStrikesAfterRearm() {
        var d = ImpactDetector()
        let one: [Double] = [0, 0.6, 1.4, 1.1, 0.3, -0.2, -1.4, -0.5, 0, 0]
        // The second shake comes well after the refractory time.
        var wave = one + [Double](repeating: 0, count: 20) + one + [0, 0]
        // A rebound alone, before any downbeat, never strikes.
        var e = ImpactDetector()
        XCTAssertEqual(hits(&e, [0, -0.8, -1.8, -0.7, 0]).count, 0)
        XCTAssertEqual(hits(&d, wave).count, 2)
        // Two downbeats closer than the refractory time count once.
        var f = ImpactDetector(refractory: 0.2)
        wave = [0, 1.2, 0.2, 0, 1.3, 0.2, 0, 0]
        XCTAssertEqual(hits(&f, wave).count, 1)
    }

    func testStrikeWithoutSettlingDoesNotRetrigger() {
        var d = ImpactDetector()
        // Downward acceleration stays above half the threshold between two peaks.
        let wave: [Double] = [0, 1.2, 0.7, 0.6, 1.3, 0.8, 0.7, 1.4, 0.9]
        XCTAssertEqual(hits(&d, wave).count, 1)
    }

    func testImpactDetectorDebounces() {
        var d = ImpactDetector(thresholdG: 1.0, refractory: 0.2, touchQuiet: 0.15)
        // Gravity down −y: a downward acceleration is negative y.
        func s(_ down: Double, _ t: Double) -> UInt8? {
            d.sample(x: 0, y: -down, z: 0, gravityX: 0, gravityY: -1, gravityZ: 0, at: t)
        }
        XCTAssertNil(s(0.3, 0))
        XCTAssertNil(s(1.5, 1.0))      // rising: waits for the peak
        XCTAssertNotNil(s(1.2, 1.01))   // peak passed
        XCTAssertNil(s(2.0, 1.1))       // not re-armed yet
        XCTAssertNil(s(0.2, 1.15))      // re-armed
        XCTAssertNil(s(0, 1.3))
        XCTAssertNil(s(3.0, 1.31))
        XCTAssertNotNil(s(2.5, 1.32))
        d.touched(at: 2.0)
        XCTAssertNil(s(0, 2.0))
        XCTAssertNil(s(2.0, 2.05))
        XCTAssertNil(s(1.0, 2.06))
        XCTAssertNil(s(0, 2.4))
        XCTAssertNil(s(4.0, 2.5))
        XCTAssertEqual(s(3.0, 2.51), 127)
    }

    func testHoldAndStretchMapping() {
        XCTAssertEqual(HandpanStretch.semitones(dy: 0), 0)
        XCTAssertEqual(HandpanStretch.semitones(dy: -HandpanStretch.fullPoints), 2, accuracy: 1e-9)
        XCTAssertEqual(HandpanStretch.semitones(dy: HandpanStretch.fullPoints / 2), -1, accuracy: 1e-9)
        XCTAssertEqual(HandpanStretch.semitones(dy: -1000), 2)
        let h = PhoneHandpan()
        XCTAssertEqual(h.pitchBend(semitones: 0), [0xE0, 0x00, 0x40])
        XCTAssertEqual(h.pitchBend(semitones: 2), [0xE0, 0x7F, 0x7F])
        XCTAssertEqual(h.pitchBend(semitones: -2), [0xE0, 0x01, 0x00])
    }

    func testDefaultsAreTiltOffAndNewChoicesLoad() {
        let d = PhoneHandpanSettings()
        XCTAssertFalse(d.tilt)
        XCTAssertFalse(d.flipped)
        XCTAssertFalse(d.holdStretch)
    }

    func testSettingsRoundTrip() {
        let defaults = UserDefaults(suiteName: "PhoneHandpanTests")!
        defaults.removePersistentDomain(forName: "PhoneHandpanTests")
        XCTAssertEqual(PhoneHandpanSettings.load(defaults: defaults), PhoneHandpanSettings())
        var s = PhoneHandpanSettings(scaleID: "pygmy", output: .both, tilt: true, flipped: true, holdStretch: true)
        s.channel = 5
        s.save(defaults: defaults)
        XCTAssertEqual(PhoneHandpanSettings.load(defaults: defaults), s)
        XCTAssertTrue(HandpanOutput.both.playsBuiltIn && HandpanOutput.both.sendsMIDI)
        XCTAssertFalse(HandpanOutput.builtIn.sendsMIDI)
        XCTAssertFalse(HandpanOutput.midi.playsBuiltIn)
        XCTAssertEqual(HandpanOutput.builtIn.title(device: "iPhone"), "This iPhone")

        // An earlier save (v1, tilt on by default) keeps its scale and output, with the new defaults.
        defaults.removePersistentDomain(forName: "PhoneHandpanTests")
        let legacy = Data(#"{"scaleID":"pygmy","dingMIDI":53,"output":"both","tilt":true,"bodyTaps":false,"haptics":true,"channel":3}"#.utf8)
        defaults.set(legacy, forKey: PhoneHandpanSettings.legacyDefaultsKey)
        let m = PhoneHandpanSettings.load(defaults: defaults)
        XCTAssertEqual(m.scaleID, "pygmy")
        XCTAssertEqual(m.dingMIDI, 53)
        XCTAssertEqual(m.output, .both)
        XCTAssertFalse(m.bodyTaps)
        XCTAssertEqual(m.channel, 3)
        XCTAssertFalse(m.tilt)
        XCTAssertFalse(m.flipped)
    }
}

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
        XCTAssertEqual(PhoneHandpan.angle(field: 1, of: 8), 135)
        XCTAssertEqual(PhoneHandpan.angle(field: 2, of: 8), 225)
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

    func testImpactDetectorDebounces() {
        var d = ImpactDetector(thresholdG: 1.0, refractory: 0.2, touchQuiet: 0.15)
        XCTAssertNil(d.sample(x: 0.3, y: 0, z: 0, at: 0))
        XCTAssertNotNil(d.sample(x: 1.5, y: 0, z: 0, at: 1.0))
        XCTAssertNil(d.sample(x: 2.0, y: 0, z: 0, at: 1.1))
        XCTAssertNotNil(d.sample(x: 0, y: 3.0, z: 0, at: 1.3))
        d.touched(at: 2.0)
        XCTAssertNil(d.sample(x: 2.0, y: 0, z: 0, at: 2.05))
        XCTAssertEqual(d.sample(x: 4.0, y: 0, z: 0, at: 2.5), 127)
    }

    func testSettingsRoundTrip() {
        let defaults = UserDefaults(suiteName: "PhoneHandpanTests")!
        defaults.removePersistentDomain(forName: "PhoneHandpanTests")
        XCTAssertEqual(PhoneHandpanSettings.load(defaults: defaults), PhoneHandpanSettings())
        var s = PhoneHandpanSettings(scaleID: "pygmy", output: .both, tilt: false)
        s.channel = 5
        s.save(defaults: defaults)
        XCTAssertEqual(PhoneHandpanSettings.load(defaults: defaults), s)
        XCTAssertTrue(HandpanOutput.both.playsBuiltIn && HandpanOutput.both.sendsMIDI)
        XCTAssertFalse(HandpanOutput.builtIn.sendsMIDI)
        XCTAssertFalse(HandpanOutput.midi.playsBuiltIn)
        XCTAssertEqual(HandpanOutput.builtIn.title(device: "iPhone"), "This iPhone")
    }
}

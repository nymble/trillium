// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class PhoneMotionTests: XCTestCase {
    let still = (0.0, 0.0, 0.0)
    func rad(_ d: Double) -> Double { d * .pi / 180 }

    func noteOns(_ ms: [[UInt8]]) -> [[UInt8]] { ms.filter { $0[0] & 0xF0 == 0x90 && $0[2] > 0 } }

    func testZonesHaveHysteresis() {
        typealias P = PhoneMotionInstrument
        XCTAssertEqual(P.select(roll: 0, current: 2), 2)
        XCTAssertEqual(P.select(roll: 8, current: 2), 2, "just past the edge holds")
        XCTAssertEqual(P.select(roll: 10.5, current: 2), 3)
        XCTAssertEqual(P.select(roll: 4, current: 3), 3, "coming back holds too")
        XCTAssertEqual(P.select(roll: 3.5, current: 3), 2)
        XCTAssertEqual(P.select(roll: -80, current: 2), 0)
        XCTAssertEqual(P.select(roll: 80, current: 2), 4)
    }

    func testShakeStrikesTheSelectedNoteOnce() {
        var s = PhoneMotionSettings()
        s.tiltControllers = false
        var p = PhoneMotionInstrument(settings: s)
        var out: [[UInt8]] = []
        var t = 0.0
        // Rolled into zone 3 (G4 from C4), then one shake peaking at 1.6 g.
        for g in [0.0, 0.0, 0.9, 1.6, 0.7, 0.2, 0.0, 0.0] {
            out += p.motion(pitch: 0, roll: rad(14), userAccel: (g, 0, 0), time: t)
            t += 0.01
        }
        XCTAssertEqual(noteOns(out).count, 1)
        XCTAssertEqual(noteOns(out).first?[1], 67)
        XCTAssertEqual(p.state.strikes, 1)
        // Note-off after the note length.
        var later: [[UInt8]] = []
        while t < 1 { later += p.motion(pitch: 0, roll: rad(14), userAccel: still, time: t); t += 0.01 }
        XCTAssertEqual(later, [[0x80, 67, 0]])
    }

    func testHarderShakeIsLouder() {
        let p = PhoneMotionInstrument()
        XCTAssertEqual(p.velocity(peak: 0.6), 20)
        XCTAssertLessThan(p.velocity(peak: 1.0), p.velocity(peak: 2.0))
        XCTAssertEqual(p.velocity(peak: 5), 127)
    }

    func testOneNoteAtATime() {
        var s = PhoneMotionSettings()
        s.tiltControllers = false
        s.noteSeconds = 5
        var p = PhoneMotionInstrument(settings: s)
        var out: [[UInt8]] = []
        var t = 0.0
        for g in [1.2, 0.3] + Array(repeating: 0.0, count: 20) + [1.2, 0.3] {
            out += p.motion(pitch: 0, roll: 0, userAccel: (0, g, 0), time: t)
            t += 0.01
        }
        XCTAssertEqual(out, [[0x90, 64, 72], [0x80, 64, 0], [0x90, 64, 72]])
    }

    func testReboundWithinTheMinimumIntervalIsIgnored() {
        var s = PhoneMotionSettings()
        s.tiltControllers = false
        var p = PhoneMotionInstrument(settings: s)
        var out: [[UInt8]] = []
        var t = 0.0
        for g in [1.2, 0.2, 0.9, 0.2, 0.0] {
            out += p.motion(pitch: 0, roll: 0, userAccel: (g, 0, 0), time: t)
            t += 0.02
        }
        XCTAssertEqual(noteOns(out).count, 1)
    }

    func testTiltControllersAreRateLimitedAndOnlyOnChange() {
        var s = PhoneMotionSettings()
        s.strikes = false
        var p = PhoneMotionInstrument(settings: s)
        let first = p.motion(pitch: 0, roll: 0, userAccel: still, time: 0)
        XCTAssertEqual(first, [[0xB0, 1, 64], [0xB0, 74, 64]])
        XCTAssertEqual(p.motion(pitch: 0, roll: 0, userAccel: still, time: 0.001), [], "no change, nothing sent")
        XCTAssertEqual(p.motion(pitch: rad(30), roll: 0, userAccel: still, time: 0.005), [], "too soon after the last send")
        XCTAssertEqual(p.motion(pitch: rad(30), roll: 0, userAccel: still, time: 0.02), [[0xB0, 1, 95]])
        XCTAssertEqual(PhoneMotionInstrument.controllerValue(deg: -90), 0)
        XCTAssertEqual(PhoneMotionInstrument.controllerValue(deg: 90), 127)
    }

    func testTouchPad() {
        var p = PhoneMotionInstrument()
        XCTAssertEqual(p.touchDown(x: 0.05, y: 0), [[0x90, 60, 127]])
        XCTAssertEqual(p.touchDown(x: 0.95, y: 1), [[0x80, 60, 0], [0x90, 69, 20]])
        XCTAssertEqual(p.touchUp(), [[0x80, 69, 0]])
        XCTAssertEqual(p.touchUp(), [])
    }

    func testStopEndsTheNoteAndChannelIsUsed() {
        var s = PhoneMotionSettings()
        s.channel = 3
        var p = PhoneMotionInstrument(settings: s)
        _ = p.touchDown(x: 0.5, y: 0.5)
        XCTAssertEqual(p.stop(), [[0x83, 64, 0]])
        XCTAssertEqual(p.stop(), [])
    }

    func testSettingsRoundTrip() {
        let d = UserDefaults(suiteName: "PhoneMotionTests")!
        d.removePersistentDomain(forName: "PhoneMotionTests")
        XCTAssertEqual(PhoneMotionSettings.load(d), PhoneMotionSettings())
        var s = PhoneMotionSettings()
        s.baseNote = 67
        s.save(d)
        XCTAssertEqual(PhoneMotionSettings.load(d), s)
    }
}

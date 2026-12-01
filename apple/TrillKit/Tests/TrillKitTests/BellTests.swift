// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
import XCTest
@testable import TrillKit

/// Bell (mode 4): the app's mirror of the firmware selection, the preset,
/// and how a firmware without mode 4 is handled. Same numbers as
/// crates/instrument-events/tests/bell.rs.
final class BellTests: XCTestCase {
    func testZonesMatchTheFirmware() {
        XCTAssertEqual(Bell.zones, 5)
        XCTAssertEqual(Bell.zoneDeg, 14)
        XCTAssertEqual(Bell.hysteresisDeg, 3)
        for (z, c) in [(0, -28.0), (1, -14.0), (2, 0.0), (3, 14.0), (4, 28.0)] {
            XCTAssertEqual(Bell.zone(roll: c), z)
            XCTAssertEqual(Bell.centre(z), c)
        }
        XCTAssertEqual(Bell.zone(roll: -80), 0)
        XCTAssertEqual(Bell.zone(roll: 80), 4)
        XCTAssertEqual(Bell.edges(2).lower, -7)
        XCTAssertEqual(Bell.edges(2).upper, 7)
        XCTAssertEqual(Bell.edges(0).lower, -.infinity)
        XCTAssertEqual(Bell.edges(4).upper, .infinity)
    }

    func testTrackerHysteresisPitchHoldAndMute() {
        var t = BellTracker()
        t.update(roll: 0, pitch: 0, rawRoll: 0)
        XCTAssertEqual(t.zone, 2)
        t.update(roll: 9.9, pitch: 0, rawRoll: 9.9)
        XCTAssertEqual(t.zone, 2, "inside the 3° band")
        t.update(roll: 10.1, pitch: 0, rawRoll: 10.1)
        XCTAssertEqual(t.zone, 3)
        t.update(roll: 4.1, pitch: 0, rawRoll: 4.1)
        XCTAssertEqual(t.zone, 3)
        t.update(roll: 3.9, pitch: 0, rawRoll: 3.9)
        XCTAssertEqual(t.zone, 2)
        t.update(roll: 30, pitch: 60, rawRoll: 30)
        XCTAssertEqual(t.zone, 2, "held past 50° of pitch")
        t.update(roll: 150, pitch: 0, rawRoll: 150)
        XCTAssertTrue(t.muted)
        t.update(roll: 90, pitch: 0, rawRoll: 90)
        XCTAssertTrue(t.muted)
        t.update(roll: 28, pitch: 0, rawRoll: 28)
        XCTAssertFalse(t.muted)
        XCTAssertEqual(t.zone, 4)
    }

    func testPresetAndNotes() {
        let p = BuiltInPreset.all.first { $0.id == "bell" }!
        XCTAssertEqual(p.config[.mode], SensorMode.bell.rawValue)
        XCTAssertEqual(Bell.notes(p.config), [60, 62, 64, 67, 69])
        XCTAssertEqual(p.config[.tapThresholdCg], 50)
        XCTAssertEqual(p.config[.tapCooldownMs], 80)
        XCTAssertEqual(p.config[.noteLengthMs], 600)
        XCTAssertEqual(p.config[.velocityMin], 20)
        XCTAssertEqual(p.config[.strikeDirections], 0)
        XCTAssertEqual(p.config[.percussionEnabled], 0)
        XCTAssertTrue(p.needsStrikes)
        XCTAssertFalse(p.name.lowercased().contains("sound"))
        XCTAssertFalse(p.summary.lowercased().contains("sound"))
        var g = p.config
        g[.baseNote] = 67
        XCTAssertEqual(Bell.notes(g).map { NoteName.name(UInt8($0)) }, ["G4", "A4", "B4", "D5", "E5"])
        let lines = MappingSummary.lines(p.config)
        XCTAssertTrue(lines.contains { $0.output.contains("C4 D4 E4 G4 A4") })
        XCTAssertFalse(lines.contains { $0.input == "Tap" })
    }

    func testExistingModesAndPresetsAreUnchanged() {
        XCTAssertEqual(SensorMode.allCases.map(\.rawValue), [0, 1, 2, 3, 4])
        XCTAssertEqual(SensorMode.tiltStrike.name, "Tilt + strike")
        XCTAssertEqual(TrillParam.mode.range, 0...4)
        XCTAssertEqual(BuiltInPreset.all.first?.id, "tilt-melody")
        XCTAssertEqual(BuiltInPreset.all.map(\.id).filter { $0 != "bell" },
                       ["tilt-melody", "strum-chords", "minor-bass", "drum-strikes", "percussion", "tilt-scale",
                        "theremin", "default", "expressive-cc", "flick-gestures"])
    }

    func testScoreCountsStrikesAndDoubles() {
        var s = BellScore()
        s.noteOn(note: 64, velocity: 40, time: 1.0)
        s.noteOn(note: 64, velocity: 100, time: 1.03)
        s.noteOn(note: 67, velocity: 80, time: 1.5)
        XCTAssertEqual(s.strikes, 3)
        XCTAssertEqual(s.doubles, 1)
        XCTAssertEqual(s.lastNote, 67)
        XCTAssertEqual(Bell.band(velocity: 40), 0)
        XCTAssertEqual(Bell.band(velocity: 80), 1)
        XCTAssertEqual(Bell.band(velocity: 100), 2)
    }

    func testFollowerOnlyReportsChangesItDraws() {
        var f = BellFollower()
        XCTAssertTrue(f.update(pitch: 0, roll: 0.2, accel: [0, 0, 1], thresholdCg: 50))
        XCTAssertEqual(f.state.zone, 2)
        XCTAssertEqual(f.state.roll, 0)
        // 50 Hz of tremor under half a degree and resting gravity: no redraws.
        var changes = 0
        for i in 0..<50 {
            if f.update(pitch: 0.1, roll: i % 2 == 0 ? 0.3 : -0.3, accel: [0, 0.01, 0.995], thresholdCg: 50) { changes += 1 }
        }
        XCTAssertEqual(changes, 0)
        // A real move redraws; the zone follows with hysteresis.
        XCTAssertTrue(f.update(pitch: 0, roll: 11, accel: [0, 0, 1], thresholdCg: 50))
        XCTAssertEqual(f.state.zone, 3)
        // Level offset: the set pose reads as 0°, the middle note.
        f.setLevel(pitch: 5, roll: 20)
        f.update(pitch: 5, roll: 20.4, accel: [0, 0, 1], thresholdCg: 50)
        XCTAssertEqual(f.state.roll, 0)
        XCTAssertEqual(f.state.zone, 2)
        // A push shows on the meter; face down mutes.
        XCTAssertTrue(f.update(pitch: 5, roll: 20, accel: [0, 0, 2.75], thresholdCg: 50))
        XCTAssertEqual(f.state.push, 20)
        f.update(pitch: 0, roll: 170, accel: [0, 0, -1], thresholdCg: 50)
        XCTAssertTrue(f.state.muted)
        XCTAssertTrue(f.noMotion())
        XCTAssertNil(f.state.roll)
        XCTAssertFalse(f.noMotion())
    }
}

extension SessionTests {
    func testBellOnFirmwareWithoutMode4IsRejectedOnceThenNotResent() {
        device.strikes = true
        device.bell = false
        session.connect(now: now); pump()
        let p = BuiltInPreset.all.first { $0.id == "bell" }!
        XCTAssertTrue(session.apply(p.config, now: now))
        pump()
        XCTAssertEqual(session.rejectedMode, SensorMode.bell.rawValue)
        XCTAssertNotEqual(device.config[.mode], SensorMode.bell.rawValue)
        // The rest of the configuration still goes out; mode 4 is not resent.
        sent.removeAll()
        session.apply(p.config, now: now)
        pump()
        XCTAssertFalse(sent.contains { m in
            stride(from: 7, to: m.count - 3, by: 3).contains { m[$0] == TrillParam.mode.rawValue && m[$0 + 2] == 4 }
        })
        XCTAssertEqual(device.config[.tapThresholdCg], 50)
        // A new handshake (e.g. after installing the bundled firmware) tries again.
        device.bell = true
        session.connect(now: now); pump()
        XCTAssertNil(session.rejectedMode)
        XCTAssertTrue(session.apply(p.config, now: now))
        pump()
        XCTAssertEqual(device.config[.mode], SensorMode.bell.rawValue)
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class RoutedOutputTests: XCTestCase {
    final class Capture: @unchecked Sendable {
        var got: [[UInt8]] = []
    }

    /// With the default configuration, what reaches the "Trillium Instrument"
    /// sink is exactly what the instrument runner produced, in order: the
    /// same bytes AppMIDISource.send received before the router existed.
    func testDefaultDeliversAppGeneratedMIDIUnchanged() {
        let out = RoutedOutput()
        let source = Capture(), local = Capture()
        out.setSink(.appSource) { source.got.append($0) }
        out.setSink(.localVoice) { local.got.append($0) }
        let runner = InstrumentRunner(instrument: HandpanInstrument(scale: HandpanScale.all[0], dingMIDI: 50, layout: .clockwise))
        var direct: [[UInt8]] = []
        runner.send = { b in direct.append(b); out.send(b, from: .appGenerated) }
        // A synthetic performance: strikes going round the compass.
        var t = 0.0, taps = 0
        for k in 0..<400 {
            let strike = k % 40 == 5
            if strike { taps += 1 }
            let a = strike ? Vec3(1.5, 0.5, 1) : Vec3(0, 0, 1)
            runner.process(time: t, accel: a, gyro: Vec3(0, 0, 0), taps: taps, hostTime: t)
            t += 0.01
        }
        runner.send = nil
        XCTAssertFalse(direct.isEmpty, "the trace plays notes")
        XCTAssertEqual(source.got, direct)
        XCTAssertEqual(local.got, [])
    }

    func testMissingSinkDropsAndConfigChangeEndsNotes() {
        let out = RoutedOutput()
        let local = Capture()
        var c = RouterConfig.default
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true))
        out.setConfig(c)
        out.send([0x90, 60, 100], from: .board)
        out.setSink(.localVoice) { local.got.append($0) }
        out.send([0x90, 62, 100], from: .board)
        XCTAssertEqual(local.got, [[0x90, 62, 100]])
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: false))
        out.setConfig(c)
        XCTAssertEqual(local.got, [[0x90, 62, 100], [0x80, 60, 0], [0x80, 62, 0]])
        XCTAssertTrue(out.hasSink(.localVoice))
        XCTAssertFalse(out.hasSink(.remote))
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class InstrumentRouterTests: XCTestCase {
    typealias D = InstrumentRouter.Delivery

    /// A mixed stream like the instrument view and the board produce:
    /// notes on several channels, controllers, bend, pressure, program,
    /// notes off (both forms), All Notes Off, and things that must never
    /// be routed (system messages, short or malformed bytes).
    let stream: [[UInt8]] = [
        [0x90, 62, 100], [0x80, 62, 0], [0x99, 36, 127], [0x99, 36, 0],
        [0xB0, 1, 64], [0xB0, 74, 12], [0xE0, 0x00, 0x40], [0xE3, 0x7F, 0x7F],
        [0xD0, 90], [0xA0, 62, 30], [0xC5, 7], [0x9F, 127, 1], [0x8F, 127, 0],
        [0xB0, 120, 0], [0xB0, 123, 0], [0xF8], [0xF0, 0x7D, 0xF7], [0xFE, 0, 0], [0x90], [0x40, 1, 2],
    ]

    /// What AppMIDISource.send accepted before the router existed: 2 or 3
    /// bytes, a status byte, not a system message.
    func legacyAccepts(_ b: [UInt8]) -> Bool { b.count >= 2 && b[0] & 0x80 != 0 && b[0] < 0xF0 }

    func testDefaultReproducesTodaysOutputExactly() {
        let r = InstrumentRouter(config: .default)
        for m in stream {
            let out = r.route(m, from: .appGenerated)
            if legacyAccepts(m) {
                XCTAssertEqual(out, [D(.appSource, m)], "\(m)")
            } else {
                XCTAssertEqual(out, [], "\(m)")
            }
        }
    }

    func testDefaultRoutesNothingFromTheBoard() {
        // Before the router, the board's MIDI was only shown in the monitor.
        let r = InstrumentRouter(config: .default)
        for m in stream { XCTAssertEqual(r.route(m, from: .board), [], "\(m)") }
    }

    func testDefaultPhoneSensorsPlayOnlyTheLocalVoice() {
        let r = InstrumentRouter(config: .default)
        XCTAssertEqual(r.route([0x90, 60, 90], from: .phoneSensors), [D(.localVoice, [0x90, 60, 90])])
        XCTAssertEqual(RouterConfig.default.destinations(from: .phoneSensors), [.localVoice])
        XCTAssertFalse(RouterConfig.default.uses(.remote))
    }

    func testConfigHasEveryPairOnceInFixedOrder() {
        let c = RouterConfig(routes: [
            InstrumentRoute(source: .board, destination: .localVoice, enabled: true),
            InstrumentRoute(source: .board, destination: .localVoice, enabled: false),
        ])
        XCTAssertEqual(c.routes.count, RouteSource.allCases.count * RouteDestination.allCases.count)
        XCTAssertTrue(c.route(.board, .localVoice).enabled, "the first duplicate wins")
        XCTAssertEqual(Set(c.routes.map(\.id)).count, c.routes.count)
    }

    func testKeepOnlyChannelsAndTypes() {
        var c = RouterConfig.default
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true,
                                 passAll: false, channels: 1 << 0, kinds: [.notes]))
        let r = InstrumentRouter(config: c)
        XCTAssertEqual(r.route([0x90, 60, 100], from: .board), [D(.localVoice, [0x90, 60, 100])])
        XCTAssertEqual(r.route([0x91, 60, 100], from: .board), [], "channel 2 is not kept")
        XCTAssertEqual(r.route([0xB0, 1, 10], from: .board), [], "controllers are not kept")
        XCTAssertEqual(r.route([0xE0, 0, 64], from: .board), [], "bend is not kept")
        // All Notes Off always passes on a kept channel, so notes can end.
        XCTAssertEqual(r.route([0xB0, 123, 0], from: .board), [D(.localVoice, [0xB0, 123, 0])])
        XCTAssertEqual(r.route([0xB1, 123, 0], from: .board), [])
    }

    func testOneSourceSplitsToSeveralDestinations() {
        var c = RouterConfig.default
        c.update(InstrumentRoute(source: .board, destination: .appSource, enabled: true))
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true, passAll: false, kinds: [.notes]))
        let r = InstrumentRouter(config: c)
        XCTAssertEqual(r.route([0x90, 64, 80], from: .board),
                       [D(.appSource, [0x90, 64, 80]), D(.localVoice, [0x90, 64, 80])])
        XCTAssertEqual(r.route([0xB0, 74, 3], from: .board), [D(.appSource, [0xB0, 74, 3])])
    }

    func testRemoteRoutesAreKeptButNotAvailable() {
        XCTAssertFalse(RouteDestination.remote.isAvailable)
        XCTAssertTrue(RouteDestination.appSource.isAvailable)
        XCTAssertTrue(RouteDestination.localVoice.isAvailable)
    }

    func testNoteOffFollowsItsNoteOnAfterTheRouteIsSwitchedOff() {
        var c = RouterConfig.default
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true))
        let r = InstrumentRouter(config: c)
        _ = r.route([0x90, 60, 100], from: .board)
        _ = r.route([0x90, 64, 100], from: .board)
        XCTAssertEqual(r.soundingCount(from: .board), 2)
        // Switching the route off ends both notes there at once.
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: false))
        let offs = r.setConfig(c)
        XCTAssertEqual(offs, [D(.localVoice, [0x80, 60, 0]), D(.localVoice, [0x80, 64, 0])])
        XCTAssertEqual(r.soundingCount(), 0)
        XCTAssertEqual(r.route([0x80, 60, 0], from: .board), [], "already ended, nothing more is sent")
    }

    func testNoteOffStillReachesADestinationAfterAFilterChange() {
        var c = RouterConfig.default
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true))
        let r = InstrumentRouter(config: c)
        _ = r.route([0x90, 60, 100], from: .board)
        // Keep notes on channel 1 only: the sounding note is still accepted, so it is not ended…
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true, passAll: false, channels: 1, kinds: [.notes]))
        XCTAssertEqual(r.setConfig(c), [])
        // …and its note-off (velocity-0 form) goes there.
        XCTAssertEqual(r.route([0x90, 60, 0], from: .board), [D(.localVoice, [0x90, 60, 0])])
        XCTAssertEqual(r.soundingCount(), 0)
    }

    func testAllNotesOffForgetsTheChannel() {
        let r = InstrumentRouter(config: .default)
        _ = r.route([0x90, 60, 100], from: .appGenerated)
        _ = r.route([0x91, 60, 100], from: .appGenerated)
        _ = r.route([0xB0, 123, 0], from: .appGenerated)
        XCTAssertEqual(r.soundingCount(), 1)
        XCTAssertEqual(r.endNotes(from: .appGenerated), [D(.appSource, [0x81, 60, 0])])
        XCTAssertEqual(r.endNotes(), [])
    }

    func testEndNotesPerSource() {
        let r = InstrumentRouter(config: .default)
        _ = r.route([0x90, 60, 100], from: .appGenerated)
        _ = r.route([0x92, 72, 100], from: .phoneSensors)
        XCTAssertEqual(r.endNotes(from: .phoneSensors), [D(.localVoice, [0x82, 72, 0])])
        XCTAssertEqual(r.soundingCount(from: .appGenerated), 1)
    }

    func testPreferenceRoundTripAndDefault() {
        let d = UserDefaults(suiteName: "InstrumentRouterTests")!
        d.removePersistentDomain(forName: "InstrumentRouterTests")
        let p = RouterPreference(defaults: d)
        XCTAssertEqual(p.config, .default)
        var c = RouterConfig.default
        c.update(InstrumentRoute(source: .board, destination: .localVoice, enabled: true, passAll: false, channels: 3, kinds: [.notes, .bend]))
        p.config = c
        XCTAssertEqual(RouterPreference(defaults: d).config, c)
        d.set(Data("not json".utf8), forKey: RouterPreference.key)
        XCTAssertEqual(p.config, .default, "a damaged preference falls back to today's behaviour")
    }

    func testMessageBytes() {
        XCTAssertEqual(MIDIMessage.noteOn(channel: 2, note: 60, velocity: 99).channelVoiceBytes, [0x92, 60, 99])
        XCTAssertEqual(MIDIMessage.pitchBend(channel: 0, value: 8192).channelVoiceBytes, [0xE0, 0x00, 0x40])
        XCTAssertEqual(MIDIMessage.programChange(channel: 15, program: 5).channelVoiceBytes, [0xCF, 5])
        XCTAssertNil(MIDIMessage.realtime(status: 0xF8).channelVoiceBytes)
        XCTAssertEqual(MessageKinds.of(status: 0xA3), .notes)
        XCTAssertNil(MessageKinds.of(status: 0xF0))
    }
}

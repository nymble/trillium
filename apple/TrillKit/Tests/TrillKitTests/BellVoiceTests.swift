// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class BellVoiceTests: XCTestCase {
    let rate = 48_000.0

    func peak(_ x: ArraySlice<Float>) -> Float { x.map(abs).max() ?? 0 }
    func rms(_ x: ArraySlice<Float>) -> Float {
        guard !x.isEmpty else { return 0 }
        return (x.map { $0 * $0 }.reduce(0, +) / Float(x.count)).squareRoot()
    }

    func testSilentUntilANote() {
        let v = BellVoice(sampleRate: rate)
        XCTAssertEqual(peak(v.render(frames: 1024)[...]), 0)
        v.handle([0xB0, 1, 64])
        v.handle([0xF8])
        XCTAssertEqual(peak(v.render(frames: 1024)[...]), 0)
    }

    func testStrikeStartsInTheNextBlockAndIsBounded() {
        let v = BellVoice(sampleRate: rate)
        v.handle([0x90, 60, 127])
        let out = v.render(frames: 256)
        // Audible within the first millisecond of the block it arrives in.
        XCTAssertGreaterThan(peak(out[0..<48]), 0.01)
        XCTAssertTrue(out.allSatisfy { $0.isFinite && abs($0) <= 1 })
        XCTAssertEqual(v.started, 1)
    }

    func testVelocitySetsLevel() {
        func level(_ vel: UInt8) -> Float {
            let v = BellVoice(sampleRate: rate)
            v.handle([0x90, 64, vel])
            return rms(v.render(frames: 4800)[...])
        }
        let soft = level(30), medium = level(80), hard = level(127)
        XCTAssertLessThan(soft, medium)
        XCTAssertLessThan(medium, hard)
        XCTAssertGreaterThan(hard / soft, 4, "a clear dynamic range")
    }

    func testMonophonicChoke() {
        let v = BellVoice(sampleRate: rate)
        v.handle([0x90, 60, 110])
        _ = v.render(frames: 480)
        v.handle([0x90, 67, 110])
        let first = v.render(frames: 480)
        XCTAssertEqual(v.soundingNote, 67)
        XCTAssertEqual(v.started, 2)
        // The new note starts at once, without waiting for the old one to fade.
        XCTAssertGreaterThan(peak(first[0..<48]), 0.01)
        // 10 ms later the old note is gone: the output equals a voice that
        // only ever played the new note.
        let solo = BellVoice(sampleRate: rate)
        solo.handle([0x90, 67, 110])
        let b = solo.render(frames: 960)
        let a = v.render(frames: 480)
        for i in 0..<480 { XCTAssertEqual(a[i], b[480 + i], accuracy: 1e-4) }
    }

    func testNoteOffDampsAndAllNotesOffChokes() {
        let ring = BellVoice(sampleRate: rate)
        ring.handle([0x90, 60, 100])
        _ = ring.render(frames: 4800)
        let damped = BellVoice(sampleRate: rate)
        damped.handle([0x90, 60, 100])
        _ = damped.render(frames: 4800)
        damped.handle([0x80, 60, 0])
        let r = rms(ring.render(frames: 24_000)[19_200...])
        let d = rms(damped.render(frames: 24_000)[19_200...])
        XCTAssertLessThan(d, r * 0.5, "a note-off shortens the ring")

        let v = BellVoice(sampleRate: rate)
        v.handle([0x90, 60, 100])
        _ = v.render(frames: 4800)
        v.handle([0xB0, 123, 0])
        let out = v.render(frames: 960)
        XCTAssertEqual(peak(out[480...]), 0, "silent within 10 ms")
        XCTAssertFalse(v.isSounding)
    }

    func testNoteOffForAnotherNoteIsIgnored() {
        let v = BellVoice(sampleRate: rate)
        v.handle([0x90, 60, 100])
        v.handle([0x80, 62, 0])
        _ = v.render(frames: 64)
        XCTAssertEqual(v.soundingNote, 60)
    }

    func testRingEndsOnItsOwn() {
        let v = BellVoice(sampleRate: rate)
        v.handle([0x90, 84, 100])
        _ = v.render(frames: Int(rate) * 6)
        XCTAssertFalse(v.isSounding)
    }

    func testQueueOverflowIsCountedNotBlocking() {
        let v = BellVoice(sampleRate: rate)
        for _ in 0..<(BellVoice.queueCapacity + 10) { v.handle([0xB0, 1, 1]) }
        XCTAssertEqual(v.droppedMessages, 10)
        _ = v.render(frames: 64)
        v.handle([0x90, 60, 100])
        XCTAssertGreaterThan(peak(v.render(frames: 64)[...]), 0)
    }
}

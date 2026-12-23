// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class HandpanVoiceTests: XCTestCase {
    private func peak(_ b: [Float]) -> Float { b.map(abs).max() ?? 0 }

    func testStrikeIsFiniteAndAudible() {
        let v = HandpanVoice(sampleRate: 48_000)
        v.strike(note: 62, velocity: 100)
        let b = v.render(frames: 4800)
        XCTAssertTrue(b.allSatisfy { $0.isFinite })
        XCTAssertGreaterThan(peak(b), 0.05)
        XCTAssertLessThanOrEqual(peak(b), 1.0)
        XCTAssertEqual(v.started, 1)
    }

    func testSilentUntilStruck() {
        let v = HandpanVoice(sampleRate: 48_000)
        XCTAssertEqual(peak(v.render(frames: 1024)), 0)
        XCTAssertFalse(v.isSounding)
    }

    func testPolyphonyRingsTogether() {
        let v = HandpanVoice(sampleRate: 48_000)
        for n: UInt8 in [62, 69, 74] { v.strike(note: n, velocity: 90) }
        _ = v.render(frames: 256)
        XCTAssertEqual(v.activeVoices, 3)
    }

    func testPolyphonyIsCapped() {
        let v = HandpanVoice(sampleRate: 48_000)
        for i in 0..<(HandpanVoice.polyphony + 6) { v.strike(note: UInt8(50 + i), velocity: 90) }
        let b = v.render(frames: 2048)
        XCTAssertEqual(v.activeVoices, HandpanVoice.polyphony)
        XCTAssertTrue(b.allSatisfy { $0.isFinite && abs($0) <= 1 })
    }

    func testSameFieldRestrikesOneVoice() {
        let v = HandpanVoice(sampleRate: 48_000)
        v.strike(note: 62, velocity: 90)
        _ = v.render(frames: 256)
        v.strike(note: 62, velocity: 90)
        _ = v.render(frames: 1024)
        XCTAssertEqual(v.activeVoices, 1)
    }

    func testNoteOffLetsItRing() {
        let v = HandpanVoice(sampleRate: 48_000)
        v.strike(note: 62, velocity: 100)
        _ = v.render(frames: 256)
        v.handle([0x80, 62, 0])
        let b = v.render(frames: 4800)
        XCTAssertGreaterThan(peak(b), 0.02)
    }

    func testDecaysToSilence() {
        let v = HandpanVoice(sampleRate: 8_000)
        v.strike(note: 62, velocity: 127)
        let early = peak(v.render(frames: 800))
        _ = v.render(frames: 8_000 * 2)
        let later = peak(v.render(frames: 800))
        XCTAssertLessThan(later, early * 0.5)
        _ = v.render(frames: 8_000 * 20)
        XCTAssertFalse(v.isSounding)
        XCTAssertEqual(peak(v.render(frames: 512)), 0)
    }

    func testAllSoundOffChokesQuicklyWithoutClick() {
        let v = HandpanVoice(sampleRate: 48_000)
        v.strike(note: 62, velocity: 127)
        v.strike(note: 69, velocity: 127)
        let before = v.render(frames: 2400)
        v.silence()
        let choke = v.render(frames: 960)
        XCTAssertFalse(v.isSounding)
        XCTAssertLessThanOrEqual(peak(choke), peak(before) + 1e-4)
        XCTAssertEqual(choke.last ?? 1, 0)
    }

    func testAttackStartsFromZero() {
        let v = HandpanVoice(sampleRate: 48_000)
        v.strike(note: 62, velocity: 127)
        let b = v.render(frames: 8)
        XCTAssertLessThan(abs(b[0]), 0.01)
    }

    func testHarderStrikesAreLouder() {
        let soft = HandpanVoice(sampleRate: 48_000), hard = HandpanVoice(sampleRate: 48_000)
        soft.strike(note: 62, velocity: 40)
        hard.strike(note: 62, velocity: 120)
        XCTAssertGreaterThan(peak(hard.render(frames: 2400)), peak(soft.render(frames: 2400)) * 1.5)
    }

    /// Fundamental estimate from upward zero crossings.
    private func frequency(_ b: ArraySlice<Float>, rate: Double) -> Double {
        var crossings = 0
        var prev: Float = 0
        for x in b {
            if prev <= 0, x > 0 { crossings += 1 }
            prev = x
        }
        return Double(crossings) * rate / Double(b.count)
    }

    func testPerNoteBendRaisesOnlyThatNote() {
        let rate = 48_000.0
        func run(_ bendNote: UInt8?, _ semis: Double) -> Double {
            let v = HandpanVoice(sampleRate: rate)
            v.strike(note: 69, velocity: 110)
            _ = v.render(frames: 480)
            if let n = bendNote { v.bend(note: n, semitones: semis) }
            let b = v.render(frames: 24_000)
            return frequency(b[2400...], rate: rate)
        }
        let plain = run(nil, 0)
        let up = run(69, 2)
        let other = run(60, 2)
        XCTAssertEqual(plain, 440, accuracy: 12)
        XCTAssertEqual(up / plain, pow(2, 2.0 / 12), accuracy: 0.03)
        XCTAssertEqual(other, plain, accuracy: 3, "bending another pitch leaves this note alone")
    }

    func testChannelPitchBendBendsRingingNotes() {
        let rate = 48_000.0
        let v = HandpanVoice(sampleRate: rate)
        v.strike(note: 69, velocity: 110)
        _ = v.render(frames: 480)
        let a = frequency(v.render(frames: 24_000)[2400...], rate: rate)
        v.handle([0xE0, 0x7F, 0x7F])
        let b = frequency(v.render(frames: 24_000)[2400...], rate: rate)
        XCTAssertEqual(b / a, pow(2, 2.0 / 12), accuracy: 0.04)
        XCTAssertTrue(v.render(frames: 4800).allSatisfy { $0.isFinite })
    }
}

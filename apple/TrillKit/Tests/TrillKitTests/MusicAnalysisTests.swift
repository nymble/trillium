// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class MusicAnalysisTests: XCTestCase {
    private func synthChord(_ freqs: [Float], sampleRate: Float, seconds: Float) -> [Float] {
        let count = Int(sampleRate * seconds)
        let gain: Float = 0.7 / Float(max(1, freqs.count))
        var out = [Float](repeating: 0, count: count)
        let twoPi = Float.pi * 2.0
        for i in 0..<count {
            let t = Float(i) / sampleRate
            var s: Float = 0
            for f in freqs {
                s += gain * sinf(twoPi * f * t)
            }
            out[i] = s
        }
        return out
    }

    func testTracksA3ToneThroughRustFFI() {
        let sr: Float = 48_000
        let core = MusicAnalysisCore(sampleRate: sr)
        let pcm = synthChord([220.0], sampleRate: sr, seconds: 0.25)
        let updated = core.push(pcm)
        XCTAssertTrue(updated)
        let snap = core.snapshot()
        XCTAssertTrue(snap.pitchDetected)
        XCTAssertEqual(snap.noteLabel, "A3")
        XCTAssertEqual(snap.midiNote, 57)
        XCTAssertLessThan(abs(snap.cents), 2.0)
    }

    func testRecognizesAMinorChordAndKeyProgression() {
        let sr: Float = 48_000
        let core = MusicAnalysisCore(sampleRate: sr)
        let progression: [[Float]] = [
            [220.0, 261.63, 329.63],           // Am
            [146.83, 174.61, 220.0],           // Dm
            [164.81, 207.65, 246.94, 293.66],  // E7
            [220.0, 261.63, 329.63],           // Am
        ]
        for chord in progression {
            let pcm = synthChord(chord, sampleRate: sr, seconds: 0.6)
            core.push(pcm)
        }
        let snap = core.snapshot()
        XCTAssertTrue(snap.chordDetected)
        XCTAssertEqual(snap.chordLabel, "Am")
        XCTAssertTrue(snap.keyDetected)
        XCTAssertEqual(snap.keyLabel, "A minor")
        XCTAssertEqual(snap.camelotCode, "8A")
    }
}

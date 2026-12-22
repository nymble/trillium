// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class MIDISynthInputTests: XCTestCase {
    func testDecodeUMPWordsToBytesAndEvents() {
        // Note On ch 0, C4 (60), vel 100
        let noteOnWord: UInt32 = 0x2090_3C64
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPWord(noteOnWord), [0x90, 60, 100])
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(noteOnWord), .noteOn(channel: 0, note: 60, velocity: 100))

        // Note On with velocity 0 decodes as Note Off
        let noteOnZero: UInt32 = 0x2092_4000
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(noteOnZero), .noteOff(channel: 2, note: 64))

        // Note Off ch 3, G4 (67)
        let noteOffWord: UInt32 = 0x2083_4300
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(noteOffWord), .noteOff(channel: 3, note: 67))

        // CC74 brightness = 96 on ch 1
        let cc74: UInt32 = 0x20B1_4A60
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(cc74), .brightness(channel: 1, value: 96))

        // CC72 ring = 110 on ch 0
        let cc72: UInt32 = 0x20B0_486E
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(cc72), .ring(channel: 0, value: 110))

        // CC120 All Sound Off & CC123 All Notes Off
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(0x20B0_7800), .allSoundOff(channel: 0))
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(0x20B5_7B00), .allNotesOff(channel: 5))

        // Pitch Bend centered (LSB=0, MSB=64 -> 8192 -> 0)
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(0x20E0_0040), .pitchBend(channel: 0, value: 0))
        // Pitch Bend max (LSB=127, MSB=127 -> 16383 -> +8191)
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(0x20E0_7F7F), .pitchBend(channel: 0, value: 8191))
        // Pitch Bend min (LSB=0, MSB=0 -> 0 -> -8192)
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPEvent(0x20E0_0000), .pitchBend(channel: 0, value: -8192))

        // Program change (2-byte message)
        XCTAssertEqual(SynthMIDIDecoder.decodeUMPWord(0x20C0_0500), [0xC0, 5])

        // Non-MT2 UMP word (e.g. Utility MT=0x0, MIDI 2.0 MT=0x4) ignored
        XCTAssertNil(SynthMIDIDecoder.decodeUMPWord(0x0000_0000))
        XCTAssertNil(SynthMIDIDecoder.decodeUMPWord(0x4090_3C00))
    }

    func testLoopGuardFiltersOwnEndpointsByIDAndName() {
        struct EP: Equatable { let id: Int32; let name: String }
        let endpoints = [
            EP(id: 1, name: "Trillium Instrument"),
            EP(id: 2, name: "Trillium Synth In"),
            EP(id: 3, name: "Renamed Own Source"),
            EP(id: 4, name: "GarageBand"),
            EP(id: 5, name: "USB Controller"),
        ]
        let ownIDs: Set<Int32> = [3]

        let filteredSources = MIDILoopGuard.filterSources(endpoints, ownIDs: ownIDs, id: \.id, name: \.name)
        XCTAssertEqual(filteredSources.map(\.name), ["GarageBand", "USB Controller"])

        let filteredDests = MIDILoopGuard.filterDestinations(endpoints, ownIDs: ownIDs, id: \.id, name: \.name)
        XCTAssertEqual(filteredDests.map(\.name), ["GarageBand", "USB Controller"])
    }

    func testVoiceSlotAcceptsBothHandpanAndBellVoices() {
        let slot = VoiceSlot()
        let handpan = SynthVoiceKind.handpan.makeVoice(sampleRate: 48_000)
        slot.install(handpan)
        slot.handle([0x90, 62, 100])
        var buf = [Float](repeating: 0, count: 256)
        buf.withUnsafeMutableBufferPointer { p in
            slot.voiceForRender()?.render(p.baseAddress!, frames: 256)
        }
        XCTAssertGreaterThan(buf.map { abs($0) }.max() ?? 0, 0.001, "HandpanVoice should render audio")

        let bell = SynthVoiceKind.bell.makeVoice(sampleRate: 48_000)
        slot.install(bell)
        slot.handle([0x90, 67, 100])
        var buf2 = [Float](repeating: 0, count: 256)
        buf2.withUnsafeMutableBufferPointer { p in
            slot.voiceForRender()?.render(p.baseAddress!, frames: 256)
        }
        XCTAssertGreaterThan(buf2.map { abs($0) }.max() ?? 0, 0.001, "BellVoice should render audio")
    }
}

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// MIDI input decoding and loop-prevention for Trillium's virtual CoreMIDI
// destination ("Trillium Synth In"). External MIDI apps and controllers can
// play our built-in synth directly, while MIDILoopGuard keeps our own
// virtual endpoints ("Trillium Instrument" and "Trillium Synth In") out of
// auto-routing and input lists so incoming MIDI never echoes back out.

import Foundation

/// High-level synth event decoded from MIDI 1.0 channel voice bytes or UMP.
public enum SynthMIDIEvent: Equatable, Sendable {
    case noteOn(channel: UInt8, note: UInt8, velocity: UInt8)
    case noteOff(channel: UInt8, note: UInt8)
    /// CC74 (filter / modal brightness, 0...127).
    case brightness(channel: UInt8, value: UInt8)
    /// CC72 (release / ring length, 0...127).
    case ring(channel: UInt8, value: UInt8)
    /// 14-bit pitch bend, signed (-8192...8191, 0 = centre).
    case pitchBend(channel: UInt8, value: Int)
    /// CC120.
    case allSoundOff(channel: UInt8)
    /// CC123.
    case allNotesOff(channel: UInt8)
}

/// Decodes UMP MIDI 1.0 channel voice words and raw MIDI 1.0 bytes into
/// synth-ready bytes and typed events. Pure Swift (tested on Linux).
public enum SynthMIDIDecoder {
    /// Decode one 32-bit UMP word. Only MIDI 1.0 Channel Voice (MT = 0x2)
    /// produces bytes; all other message types return nil.
    public static func decodeUMPWord(_ word: UInt32) -> [UInt8]? {
        guard (word >> 28) == 0x2 else { return nil }
        let status = UInt8((word >> 16) & 0xFF)
        let kind = status & 0xF0
        guard kind >= 0x80, kind <= 0xE0 else { return nil }
        let d1 = UInt8((word >> 8) & 0x7F)
        let d2 = UInt8(word & 0x7F)
        if kind == 0xC0 || kind == 0xD0 {
            return [status, d1]
        }
        return [status, d1, d2]
    }

    /// Decode a MIDI 1.0 channel voice byte array into a SynthMIDIEvent.
    public static func decodeEvent(from bytes: [UInt8]) -> SynthMIDIEvent? {
        guard bytes.count >= 2 else { return nil }
        let status = bytes[0]
        guard status >= 0x80, status < 0xF0 else { return nil }
        let kind = status & 0xF0
        let ch = status & 0x0F
        let d1 = bytes[1] & 0x7F
        let d2 = bytes.count > 2 ? (bytes[2] & 0x7F) : 0

        switch kind {
        case 0x80:
            return .noteOff(channel: ch, note: d1)
        case 0x90:
            return d2 == 0 ? .noteOff(channel: ch, note: d1) : .noteOn(channel: ch, note: d1, velocity: d2)
        case 0xB0:
            switch d1 {
            case 74: return .brightness(channel: ch, value: d2)
            case 72: return .ring(channel: ch, value: d2)
            case 120: return .allSoundOff(channel: ch)
            case 123: return .allNotesOff(channel: ch)
            default: return nil
            }
        case 0xE0:
            let raw = (Int(d2) << 7) | Int(d1)
            return .pitchBend(channel: ch, value: raw - 8192)
        default:
            return nil
        }
    }

    /// Convenience: decode a single UMP word directly to a SynthMIDIEvent.
    public static func decodeUMPEvent(_ word: UInt32) -> SynthMIDIEvent? {
        guard let bytes = decodeUMPWord(word) else { return nil }
        return decodeEvent(from: bytes)
    }
}

/// Loop-prevention filtering for Trillium's own virtual CoreMIDI endpoints.
public enum MIDILoopGuard {
    public static let ownSourceName = "Trillium Instrument"
    public static let ownDestinationName = "Trillium Synth In"

    public static func isOwnEndpoint(id: Int32, name: String, ownIDs: Set<Int32>) -> Bool {
        if ownIDs.contains(id) { return true }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == ownSourceName || trimmed == ownDestinationName
    }

    /// Filter out Trillium's own virtual endpoints from an input source list.
    public static func filterSources<T>(
        _ endpoints: [T],
        ownIDs: Set<Int32>,
        id: (T) -> Int32,
        name: (T) -> String
    ) -> [T] {
        endpoints.filter { !isOwnEndpoint(id: id($0), name: name($0), ownIDs: ownIDs) }
    }

    /// Filter out Trillium's own virtual endpoints from an output destination list
    /// so we never route our own MIDI output back into "Trillium Synth In".
    public static func filterDestinations<T>(
        _ endpoints: [T],
        ownIDs: Set<Int32>,
        id: (T) -> Int32,
        name: (T) -> String
    ) -> [T] {
        endpoints.filter { !isOwnEndpoint(id: id($0), name: name($0), ownIDs: ownIDs) }
    }
}

#if canImport(CoreMIDI)
import CoreMIDI

/// Virtual CoreMIDI destination ("Trillium Synth In") so other MIDI apps and
/// controllers on the device can play Trillium's built-in synth directly.
/// Incoming messages go straight to the synth callback and are never echoed
/// back to "Trillium Instrument".
public final class AppMIDISynthDestination: @unchecked Sendable {
    public static let defaultName = MIDILoopGuard.ownDestinationName

    private var client = MIDIClientRef()
    private var destination = MIDIEndpointRef()
    public let name: String

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func increment() { lock.lock(); count &+= 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    }

    private let counter = Counter()

    public var messagesReceived: Int { counter.value }

    public init(name: String = AppMIDISynthDestination.defaultName,
                onMessage: @escaping @Sendable ([UInt8]) -> Void) throws {
        self.name = name
        var status = MIDIClientCreateWithBlock("\(name) Client" as CFString, &client) { _ in }
        guard status == noErr else { throw MIDIClient.Failure(call: "MIDIClientCreateWithBlock", status: status) }

        let ctr = counter
        status = MIDIDestinationCreateWithProtocol(client, name as CFString, ._1_0, &destination) { list, _ in
            MIDIClient.forEachPacket(list) { _, words in
                for word in words {
                    if let bytes = SynthMIDIDecoder.decodeUMPWord(word) {
                        ctr.increment()
                        onMessage(bytes)
                    }
                }
            }
        }
        guard status == noErr else { throw MIDIClient.Failure(call: "MIDIClientCreateWithBlock", status: status) }

        let countLock = lock
        var localRef: AppMIDISynthDestination?
        status = MIDIDestinationCreateWithProtocol(client, name as CFString, ._1_0, &destination) { [weak self] list, _ in
            _ = localRef
            MIDIClient.forEachPacket(list) { _, words in
                for word in words {
                    if let bytes = SynthMIDIDecoder.decodeUMPWord(word) {
                        if let me = self {
                            countLock.lock()
                            me.receivedCount &+= 1
                            countLock.unlock()
                        }
                        onMessage(bytes)
                    }
                }
            }
        }
        localRef = nil
        guard status == noErr else {
            MIDIClientDispose(client)
            throw MIDIClient.Failure(call: "MIDIDestinationCreateWithProtocol", status: status)
        }
    }

    deinit {
        MIDIEndpointDispose(destination)
        MIDIClientDispose(client)
    }

    /// CoreMIDI unique ID of this virtual destination (for loop prevention).
    public var uniqueID: MIDIUniqueID {
        var id: MIDIUniqueID = 0
        MIDIObjectGetIntegerProperty(destination, kMIDIPropertyUniqueID, &id)
        return id
    }
}
#endif

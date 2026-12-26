// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Swift wrapper around the MIT-licensed trillium-dsp C99 ABI
// (TrilliumDSP.xcframework) plus CoreMIDI virtual source output
// ("Trillium Analysis") for detected notes and chords.

import Foundation
import TrilliumDSPFFI

public enum MusicPitchClass {
    public static let names: [String] = [
        "C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"
    ]

    public static func name(_ pc: UInt8) -> String {
        names[Int(pc) % 12]
    }
}

public enum MusicChordQuality: UInt8, Sendable, Equatable {
    case none = 0
    case major = 1
    case minor = 2
    case dominant7 = 3
    case major7 = 4
    case minor7 = 5
    case diminished = 6
    case augmented = 7
    case sus4 = 8

    public var suffix: String {
        switch self {
        case .none: return ""
        case .major: return ""
        case .minor: return "m"
        case .dominant7: return "7"
        case .major7: return "maj7"
        case .minor7: return "m7"
        case .diminished: return "dim"
        case .augmented: return "aug"
        case .sus4: return "sus4"
        }
    }

    public var intervals: [UInt8] {
        switch self {
        case .none: return []
        case .major: return [0, 4, 7]
        case .minor: return [0, 3, 7]
        case .dominant7: return [0, 4, 7, 10]
        case .major7: return [0, 4, 7, 11]
        case .minor7: return [0, 3, 7, 10]
        case .diminished: return [0, 3, 6]
        case .augmented: return [0, 4, 8]
        case .sus4: return [0, 5, 7]
        }
    }

    public func midiVoicing(root: UInt8) -> [UInt8] {
        let base: UInt8 = 48 + (root % 12)
        return intervals.map { base + $0 }
    }
}

public struct MusicAnalysisSnapshot: Sendable, Equatable {
    public var pitchDetected: Bool = false
    public var midiNote: UInt8 = 0
    public var pitchClass: UInt8 = 0
    public var octave: Int8 = 0
    public var frequencyHz: Float = 0
    public var cents: Float = 0
    public var pitchConfidence: Float = 0

    public var chordDetected: Bool = false
    public var chordRoot: UInt8 = 0
    public var chordQuality: MusicChordQuality = .none
    public var chordToneMask: UInt16 = 0
    public var chordConfidence: Float = 0
    public var chordHoldMs: UInt32 = 0
    public var chordAlternates: [String] = []

    public var keyDetected: Bool = false
    public var keyTonic: UInt8 = 0
    public var keyIsMinor: Bool = false
    public var keyConfidence: Float = 0
    public var keyAlternates: [String] = []

    public var chromaActive: Bool = false
    public var chroma: [Float] = Array(repeating: 0, count: 12)
    public var rmsDbfs: Float = -96
    public var peakDbfs: Float = -96
    public var a4Hz: Float = 440

    public init() {}

    public var noteLabel: String {
        guard pitchDetected else { return "--" }
        return "\(MusicPitchClass.name(pitchClass))\(octave)"
    }

    public var chordLabel: String {
        guard chordDetected, chordQuality != .none else { return "--" }
        return "\(MusicPitchClass.name(chordRoot))\(chordQuality.suffix)"
    }

    public var chordMidiVoicing: [UInt8] {
        guard chordDetected, chordQuality != .none else { return [] }
        return chordQuality.midiVoicing(root: chordRoot)
    }

    public var keyLabel: String {
        guard keyDetected else { return "--" }
        return "\(MusicPitchClass.name(keyTonic)) \(keyIsMinor ? "minor" : "major")"
    }

    public var camelotCode: String {
        guard keyDetected else { return "--" }
        let major = ["8B", "3B", "10B", "5B", "12B", "7B", "2B", "9B", "4B", "11B", "6B", "1B"]
        let minor = ["5A", "12A", "7A", "2A", "9A", "4A", "11A", "6A", "1A", "8A", "3A", "10A"]
        let idx = Int(keyTonic) % 12
        return keyIsMinor ? minor[idx] : major[idx]
    }

    init(c: TrilliumAnalysisSnapshotC) {
        self.pitchDetected = c.pitch_detected != 0
        self.midiNote = c.midi_note
        self.pitchClass = c.pitch_class
        self.octave = c.octave
        self.frequencyHz = c.frequency_hz
        self.cents = c.cents
        self.pitchConfidence = c.pitch_confidence

        self.chordDetected = c.chord_detected != 0
        self.chordRoot = c.chord_root
        self.chordQuality = MusicChordQuality(rawValue: c.chord_quality) ?? .none
        self.chordToneMask = c.chord_tone_mask
        self.chordConfidence = c.chord_confidence
        self.chordHoldMs = c.chord_hold_ms

        var cAlts: [String] = []
        let ca0 = c.chord_alt.0
        if let q0 = MusicChordQuality(rawValue: ca0.quality), q0 != .none, ca0.score > 0.3 {
            cAlts.append("\(MusicPitchClass.name(ca0.root))\(q0.suffix)")
        }
        let ca1 = c.chord_alt.1
        if let q1 = MusicChordQuality(rawValue: ca1.quality), q1 != .none, ca1.score > 0.3 {
            cAlts.append("\(MusicPitchClass.name(ca1.root))\(q1.suffix)")
        }
        self.chordAlternates = cAlts

        self.keyDetected = c.key_detected != 0
        self.keyTonic = c.key_tonic
        self.keyIsMinor = c.key_is_minor != 0
        self.keyConfidence = c.key_confidence

        var kAlts: [String] = []
        let ka0 = c.key_alt.0
        if ka0.score > 0.1 {
            kAlts.append("\(MusicPitchClass.name(ka0.tonic)) \(ka0.is_minor != 0 ? "minor" : "major")")
        }
        let ka1 = c.key_alt.1
        if ka1.score > 0.1 {
            kAlts.append("\(MusicPitchClass.name(ka1.tonic)) \(ka1.is_minor != 0 ? "minor" : "major")")
        }
        self.keyAlternates = kAlts

        self.chromaActive = c.chroma_active != 0
        self.chroma = [
            c.chroma.0, c.chroma.1, c.chroma.2, c.chroma.3,
            c.chroma.4, c.chroma.5, c.chroma.6, c.chroma.7,
            c.chroma.8, c.chroma.9, c.chroma.10, c.chroma.11
        ]
        self.rmsDbfs = c.rms_dbfs
        self.peakDbfs = c.peak_dbfs
        self.a4Hz = c.a4_hz
    }
}

/// Thread-safe Swift wrapper around the Rust `TrilliumAnalyzer` C ABI.
public final class MusicAnalysisCore: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: OpaquePointer?

    public init(sampleRate: Float) {
        self.handle = trillium_analyzer_new(sampleRate)
    }

    deinit {
        lock.lock()
        if let h = handle {
            trillium_analyzer_free(h)
            handle = nil
        }
        lock.unlock()
    }

    public func reset() {
        lock.lock()
        if let h = handle {
            trillium_analyzer_reset(h)
        }
        lock.unlock()
    }

    public func setA4Hz(_ a4Hz: Float) {
        lock.lock()
        if let h = handle {
            trillium_analyzer_set_a4(h, a4Hz)
        }
        lock.unlock()
    }

    @discardableResult
    public func push(samples: UnsafePointer<Float>, count: Int) -> Bool {
        guard count > 0 else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let h = handle else { return false }
        return trillium_analyzer_push_samples(h, samples, count)
    }

    @discardableResult
    public func push(_ samples: [Float]) -> Bool {
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return false }
            return push(samples: base, count: buf.count)
        }
    }

    public func snapshot() -> MusicAnalysisSnapshot {
        var raw = TrilliumAnalysisSnapshotC()
        lock.lock()
        if let h = handle {
            trillium_analyzer_snapshot(h, &raw)
        }
        lock.unlock()
        return MusicAnalysisSnapshot(c: raw)
    }
}

#if canImport(CoreMIDI)
/// Emits detected notes (Channel 1) and chords (Channel 2) over a CoreMIDI
/// virtual source named "Trillium Analysis".
public final class AnalysisMIDIOutput: @unchecked Sendable {
    public static let sourceName = "Trillium Analysis"

    private let lock = NSLock()
    private let source: AppMIDISource?
    private var activeNote: UInt8?
    private var activeChordNotes: [UInt8] = []

    public var isAvailable: Bool { source != nil }

    public init() {
        self.source = try? AppMIDISource(name: Self.sourceName)
    }

    deinit {
        allNotesOff()
    }

    public func update(
        snapshot: MusicAnalysisSnapshot,
        emitNotes: Bool,
        emitChords: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        guard let src = source else { return }

        // Channel 1 (0x90 / 0x80): monophonic detected note
        let nextNote: UInt8? = (emitNotes && snapshot.pitchDetected && snapshot.pitchConfidence > 0.7)
            ? snapshot.midiNote
            : nil
        if nextNote != activeNote {
            if let prev = activeNote {
                src.send([0x80, prev, 0])
            }
            if let next = nextNote {
                let vel = UInt8(max(40, min(127, Int((snapshot.rmsDbfs + 60.0) * 2.1))))
                src.send([0x90, next, vel])
            }
            activeNote = nextNote
        }

        // Channel 2 (0x91 / 0x81): detected chord voicing
        let nextChord: [UInt8] = (emitChords && snapshot.chordDetected && snapshot.chordConfidence > 0.65)
            ? snapshot.chordMidiVoicing
            : []
        if nextChord != activeChordNotes {
            for prev in activeChordNotes {
                src.send([0x81, prev, 0])
            }
            for n in nextChord {
                src.send([0x91, n, 92])
            }
            activeChordNotes = nextChord
        }
    }

    public func allNotesOff() {
        lock.lock()
        defer { lock.unlock() }
        guard let src = source else { return }
        if let prev = activeNote {
            src.send([0x80, prev, 0])
            activeNote = nil
        }
        for prev in activeChordNotes {
            src.send([0x81, prev, 0])
        }
        activeChordNotes = []
    }
}
#endif

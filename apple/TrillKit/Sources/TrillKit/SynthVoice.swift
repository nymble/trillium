// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Shared voice interface for Trillium's built-in synthesis. HandpanVoice and
// BellVoice both conform today, and the same protocol is the seam where the
// Rust motion-synth FFI backend can plug in later without changing the audio
// engine or CoreMIDI bus.

import Foundation

/// Selectable built-in synthesis voice.
public enum SynthVoiceKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case handpan
    case bell

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .handpan: return "Handpan"
        case .bell: return "Bell"
        }
    }

    public func makeVoice(sampleRate: Double) -> any SynthVoice {
        switch self {
        case .handpan: return HandpanVoice(sampleRate: sampleRate)
        case .bell: return BellVoice(sampleRate: sampleRate)
        }
    }
}

/// Real-time audio voice driven by MIDI 1.0 channel voice messages.
public protocol SynthVoice: AnyObject, Sendable {
    var sampleRate: Float { get }
    func handle(_ bytes: [UInt8])
    func render(_ out: UnsafeMutablePointer<Float>, frames: Int)
    func silence()
}

extension HandpanVoice: SynthVoice {}

extension BellVoice: SynthVoice {
    public func silence() { handle([0xB0, 120, 0]) }
}

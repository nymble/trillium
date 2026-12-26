// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Coordinates the shared iOS AVAudioSession between playback engines
// (AppSynthEngine, SilentAudioKeepAlive) and live microphone capture
// (AnalysisSession) so playback restarts do not downgrade an active
// .playAndRecord session back to .playback.

import Foundation
#if os(iOS) && canImport(AVFAudio)
import AVFAudio
#endif

public enum AudioSessionMode: Equatable, Sendable {
    case playback
    case playAndRecord
}

public final class AudioSessionCoordinator: @unchecked Sendable {
    public static let shared = AudioSessionCoordinator()

    private let lock = NSLock()
    private var recordUsers: Set<String> = []

    public init() {}

    /// True while at least one caller holds live microphone capture.
    public var isRecordingActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !recordUsers.isEmpty
    }

    public var desiredMode: AudioSessionMode {
        isRecordingActive ? .playAndRecord : .playback
    }

    /// Register a recording user and configure the iOS audio session for
    /// play-and-record microphone capture.
    public func beginRecording(user: String) throws {
        lock.lock()
        recordUsers.insert(user)
        lock.unlock()

        #if os(iOS) && canImport(AVFAudio)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
            )
            try session.setActive(true)
        } catch {
            lock.lock()
            recordUsers.remove(user)
            lock.unlock()
            throw error
        }
        #endif
    }

    /// Release a recording user. When no recording users remain on iOS,
    /// restores the normal mixable playback session.
    public func endRecording(user: String) {
        lock.lock()
        recordUsers.remove(user)
        let stillRecording = !recordUsers.isEmpty
        lock.unlock()

        #if os(iOS) && canImport(AVFAudio)
        if !stillRecording {
            let session = AVAudioSession.sharedInstance()
            if session.category == .playAndRecord {
                try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try? session.setActive(true)
            }
        }
        #endif
    }

    /// Configure the iOS audio session for mixable playback. While a
    /// recording user is active, keeps the existing .playAndRecord session
    /// intact instead of downgrading it to .playback.
    public func configureForPlayback(preferredIOBufferDuration: TimeInterval? = nil) throws {
        #if os(iOS) && canImport(AVFAudio)
        let session = AVAudioSession.sharedInstance()
        if !isRecordingActive && session.category != .playAndRecord {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            if let duration = preferredIOBufferDuration {
                try? session.setPreferredIOBufferDuration(duration)
            }
        }
        try session.setActive(true)
        #endif
    }
}

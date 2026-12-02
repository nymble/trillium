// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Bell (firmware mode 4, docs/midi-mapping.md): choosing the configuration,
// the key, Set level, and following the selected note from telemetry. The
// board decides what plays; nothing here sends notes. While the board plays
// Bell, the app's own instrument notes are paused (AppModel.tick), so one
// strike is one note.

import Foundation
import TrillKit

/// What the Bell screen draws. Only BellView observes it; it changes when
/// the drawn state changes (whole degrees, meter steps, zone, mute) or a
/// note-on arrives, never once per telemetry frame.
@MainActor
final class BellDisplay: ObservableObject {
    @Published var state = BellDisplayState()
    @Published var score = BellScore()
}

extension AppModel {
    /// Telemetry rate while the Bell screen is open (only for the display).
    static let bellTelemetryRateHz = 50

    /// The Bell configuration (built-in, with the user's refinements).
    var bellPreset: BuiltInPreset? { builtIns.first { $0.id == "bell" } }

    /// What the board is set to (or the editor, when not connected).
    var bellConfig: DeviceConfig { session.acknowledged ?? draft }

    /// The board is playing Bell.
    var bellActive: Bool { SensorMode(rawValue: bellConfig[.mode]) == .bell }

    /// The board's firmware refused mode 4: it predates Bell.
    var bellNeedsFirmware: Bool { session.rejectedMode == SensorMode.bell.rawValue }

    /// Load the Bell configuration and send it to the board.
    func useBell() {
        guard let p = bellPreset else { return }
        use(p.config)
        bellDisplay.score.reset()
    }

    /// Move Bell to another key (base note); the five notes follow.
    func setBellKey(_ base: Int) {
        var d = draft
        d[.baseNote] = max(0, min(127, base))
        draft = d
        if session.isReady { applyDraft() }
    }

    /// Take the current orientation as level, on the board and on screen.
    func setBellLevel() {
        perform(.zeroOrientation)
        if let f = liveTelemetry.latest, f.imuValid { bellFollower.setLevel(pitch: f.pitch, roll: f.roll) }
        bellFramesSeen = -1
        bellTick()
    }

    func openFirmware() {
        settingsPath = [.firmware]
        tab = .settings
    }

    /// Follow the newest frame (from the 30 Hz UI timer while the screen is
    /// open). Publishes only when the drawn state changes.
    func bellTick() {
        let n = liveTelemetry.framesReceived
        guard n != bellFramesSeen else { return }
        bellFramesSeen = n
        let changed: Bool
        if let f = liveTelemetry.latest, f.imuValid {
            changed = bellFollower.update(pitch: f.pitch, roll: f.roll, accel: f.accel,
                                          thresholdCg: bellConfig[.tapThresholdCg])
        } else {
            changed = bellFollower.noMotion()
        }
        if changed { bellDisplay.state = bellFollower.state }
    }
}

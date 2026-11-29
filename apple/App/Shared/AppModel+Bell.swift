// SPDX-License-Identifier: GPL-3.0-only
//
// Bell (firmware mode 4, docs/midi-mapping.md): choosing the configuration,
// the key, Set level, and following the selected note from telemetry. The
// board decides what plays; nothing here sends notes.

import Foundation
import TrillKit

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
        bellScore.reset()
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
        if let f = liveTelemetry.latest, f.imuValid { bellLevel = (f.pitch, f.roll) }
        bellTracker.reset()
    }

    func openFirmware() {
        settingsPath = [.firmware]
        tab = .settings
    }

    /// Follow the latest frame (called from the UI timer while visible).
    func bellTick() {
        guard let f = liveTelemetry.latest, f.imuValid else { return }
        var roll = f.roll - bellLevel.roll
        if roll > 180 { roll -= 360 } else if roll < -180 { roll += 360 }
        var t = bellTracker
        t.update(roll: roll, pitch: f.pitch - bellLevel.pitch, rawRoll: f.roll)
        if t != bellTracker { bellTracker = t }
    }

    /// Strength of the current push, 0...1 against the strike threshold
    /// scale: |a| above 1 g, from the latest frame (display only; the board
    /// measures strikes at 833 Hz).
    var bellPush: Double {
        guard let f = liveTelemetry.latest, f.imuValid else { return 0 }
        let a = f.accel
        let mag = (a[0] * a[0] + a[1] * a[1] + a[2] * a[2]).squareRoot()
        return max(0, min(1, (mag - 1) / (Double(bellConfig[.tapThresholdCg]) / 100 + Bell.fullG)))
    }
}

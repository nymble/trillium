// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Closing a full-screen instrument. Stopping the audio engine, haptics and
// motion updates, disposing the app's MIDI source and unlocking the
// orientation all run on the main thread and can take long enough to stall
// the dismissal animation, so the close button felt laggy. The instrument
// ends its notes at once, dismisses, and runs that teardown shortly after
// the dismissal animation has finished. If the same instrument opens again
// before then, the pending teardown is skipped so it cannot stop the new
// session.

import SwiftUI

@MainActor
enum InstrumentTeardown {
    /// Time for the full-screen cover or sheet dismissal animation to finish.
    static let delay: TimeInterval = 0.6

    private static var openings: [String: Int] = [:]

    /// Call when an instrument appears.
    static func noteOpened(_ instrument: String) {
        openings[instrument, default: 0] += 1
    }

    /// Runs `work` on the main thread after the dismissal animation, unless
    /// `instrument` was opened again in the meantime.
    static func afterDismissal(_ instrument: String, _ work: @escaping @MainActor () -> Void) {
        let opened = openings[instrument, default: 0]
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            Task { @MainActor in
                guard openings[instrument, default: 0] == opened else { return }
                work()
            }
        }
    }
}

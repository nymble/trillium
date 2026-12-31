// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class AudioSessionCoordinatorTests: XCTestCase {
    func testTracksRecordingUsersAndDesiredMode() throws {
        let coord = AudioSessionCoordinator()
        XCTAssertFalse(coord.isRecordingActive)
        XCTAssertEqual(coord.desiredMode, .playback)

        try coord.beginRecording(user: "analysis")
        XCTAssertTrue(coord.isRecordingActive)
        XCTAssertEqual(coord.desiredMode, .playAndRecord)

        // Playback configuration does not clear active recording state.
        try coord.configureForPlayback(preferredIOBufferDuration: 0.005)
        XCTAssertTrue(coord.isRecordingActive)
        XCTAssertEqual(coord.desiredMode, .playAndRecord)

        // Second user keeps recording active after the first ends.
        try coord.beginRecording(user: "aux")
        coord.endRecording(user: "analysis")
        XCTAssertTrue(coord.isRecordingActive)
        XCTAssertEqual(coord.desiredMode, .playAndRecord)

        coord.endRecording(user: "aux")
        XCTAssertFalse(coord.isRecordingActive)
        XCTAssertEqual(coord.desiredMode, .playback)
    }
}

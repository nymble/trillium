// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// CI helper: launch Trillium on an iPad Simulator, switch tabs with launch
// arguments, rotate, and write named PNGs into the test runner's Documents
// folder. Not a product behaviour test. The Simulator has no USB MIDI
// device, so Home shows the disconnected / plug-in prompt.

import XCTest

final class SimulatorScreenshots: XCTestCase {
    func testCaptureMainScreens() throws {
        let out = try Self.outputDirectory()
        // "instrument" opens the instrument view from Presets with synthetic
        // motion (--instrument-demo), since the Simulator has no board.
        let tabs = ["home", "presets", "sensors", "settings", "instrument"]
        let device = XCUIDevice.shared

        for tab in tabs {
            let app = XCUIApplication()
            app.launchArguments = ["--skip-splash", "--tab=\(tab)", "-AppleInterfaceStyle", "Light"]
                + (tab == "instrument" ? ["--instrument-demo"] : [])
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            // Allow the first frame (and any tab change) to settle.
            Thread.sleep(forTimeInterval: 1.0)

            device.orientation = .portrait
            Thread.sleep(forTimeInterval: 1.0)
            try Self.writeScreenshot(name: "\(tab)-portrait", to: out)

            device.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 1.0)
            try Self.writeScreenshot(name: "\(tab)-landscape", to: out)

            device.orientation = .portrait
            app.terminate()
        }

        // Full-screen instruments opened directly (--open=handpan|hex).
        for instrument in ["handpan", "hex"] {
            let app = XCUIApplication()
            app.launchArguments = ["--skip-splash", "--open=\(instrument)", "-AppleInterfaceStyle", "Light"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            Thread.sleep(forTimeInterval: 1.5)

            device.orientation = .portrait
            Thread.sleep(forTimeInterval: 1.5)
            try Self.writeScreenshot(name: "\(instrument)-portrait", to: out)

            device.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 1.5)
            try Self.writeScreenshot(name: "\(instrument)-landscape", to: out)

            device.orientation = .portrait
            app.terminate()
        }
    }

    func testCaptureHarmonyInstruments() throws {
        let out = try Self.outputDirectory()
        let device = XCUIDevice.shared
        for instrument in ["tonnetz", "cube-dance"] {
            let app = XCUIApplication()
            app.launchArguments = ["--skip-splash", "--open=\(instrument)", "-AppleInterfaceStyle", "Light"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            let id = instrument == "tonnetz" ? "tonnetz-close" : "cubedance-close"
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 10))

            device.orientation = .portrait
            Thread.sleep(forTimeInterval: 1.5)
            try Self.writeScreenshot(name: "\(instrument)-portrait", to: out)

            device.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 1.5)
            try Self.writeScreenshot(name: "\(instrument)-landscape", to: out)

            device.orientation = .portrait
            app.terminate()
        }
    }

    private static func outputDirectory() throws -> URL {
        let dir = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ipad-shots", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func writeScreenshot(name: String, to dir: URL) throws {
        let data = XCUIScreen.main.screenshot().pngRepresentation
        XCTAssertGreaterThan(data.count, 100, "empty screenshot for \(name)")
        try data.write(to: dir.appendingPathComponent("\(name).png"), options: .atomic)
    }
}

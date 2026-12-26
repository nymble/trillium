// swift-tools-version:5.9
// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// TrillKit: protocol codec, MIDI monitor model, presets, UF2 validation,
// real-time music analysis (via trillium-dsp MIT XCFramework), and
// (on Apple platforms) the CoreMIDI adapter shared by the Trill Mac and iOS
// apps.
import PackageDescription

let package = Package(
    name: "TrillKit",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "TrillKit", targets: ["TrillKit"]),
    ],
    targets: [
        .binaryTarget(
            name: "TrilliumDSPFFI",
            path: "Frameworks/TrilliumDSP.xcframework"
        ),
        .target(
            name: "TrillKit",
            dependencies: ["TrilliumDSPFFI"]
        ),
        .testTarget(
            name: "TrillKitTests",
            dependencies: ["TrillKit"]
        ),
    ]
)

// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class HexInstrumentTests: XCTestCase {
    func testExact35CellTableCenteredOnC4() {
        let layout = HexLayout(transpose: 0)
        XCTAssertEqual(layout.keys.count, 35)
        XCTAssertEqual(layout.centerNoteName, "C4")

        // Expected 7x5 note map from the specification (Row 1..5, Col 1..7).
        let expected: [[String]] = [
            ["D4",  "F♯4", "A4",  "C♯5", "E5",  "G♯5", "B5"],
            ["C♯4", "F4",  "G♯4", "C5",  "D♯5", "G5",  "A♯5"],
            ["C4",  "E4",  "G4",  "B4",  "D5",  "F♯5", "A5"],
            ["B3",  "D♯4", "F♯4", "A♯4", "C♯5", "F5",  "G♯5"],
            ["A♯3", "D4",  "F4",  "A4",  "C5",  "E5",  "G5"],
        ]

        for row in 0..<5 {
            for col in 0..<7 {
                let key = try! XCTUnwrap(layout.key(col: col, row: row))
                XCTAssertEqual(key.noteName, expected[row][col],
                               "Mismatch at row \(row + 1) col \(col + 1) (q=\(key.q), r=\(key.r))")
            }
        }

        // Verify exact C4 at Row 3 Col 1 and overall span A♯3 (58) to B5 (83).
        XCTAssertEqual(layout.key(col: 0, row: 2)?.midi, 60)
        XCTAssertEqual(layout.keys.map(\.midi).min(), 58)
        XCTAssertEqual(layout.keys.map(\.midi).max(), 83)
    }

    func testAxisIntervals() {
        let layout = HexLayout(transpose: 0)
        // Straight down (dq=0, dr=+1): -1 semitone
        for col in 0..<7 {
            for row in 0..<4 {
                let a = layout.key(col: col, row: row)!
                let b = layout.key(col: col, row: row + 1)!
                XCTAssertEqual(Int(b.midi) - Int(a.midi), -1)
            }
        }
        // Up-right (dq=+1, dr=-1) = +4 semitones (Major 3rd)
        // Down-right (dq=+1, dr=0) = +3 semitones (Minor 3rd)
        // Two steps right (col -> col+2, same row) = +7 semitones (Perfect 5th)
        let c4 = layout.key(col: 0, row: 2)! // C4
        let e4 = layout.key(col: 1, row: 2)! // E4 (even 1-based col 2 is shifted up -> up-right)
        let g4 = layout.key(col: 2, row: 2)! // G4 (two steps right = P5)
        let eb4 = layout.key(col: 1, row: 3)! // D♯4 (down-right from C4 = m3)
        XCTAssertEqual(Int(e4.midi) - Int(c4.midi), 4)
        XCTAssertEqual(Int(eb4.midi) - Int(c4.midi), 3)
        XCTAssertEqual(Int(g4.midi) - Int(c4.midi), 7)
    }

    func testIntervalRoleHighlighting() {
        let layout = HexLayout(transpose: 0)
        // Roots: all Cs (C4, C5)
        let roots = layout.keys.filter { $0.role == .root }
        XCTAssertFalse(roots.isEmpty)
        XCTAssertTrue(roots.allSatisfy { Int($0.midi) % 12 == 0 })
        // Fifths: all Gs (G4, G5)
        let fifths = layout.keys.filter { $0.role == .fifth }
        XCTAssertFalse(fifths.isEmpty)
        XCTAssertTrue(fifths.allSatisfy { Int($0.midi) % 12 == 7 })

        // Transposed up +2 semitones (centered on D4): roots are Ds, fifths are As.
        let dLayout = HexLayout(transpose: 2)
        XCTAssertEqual(dLayout.centerNoteName, "D4")
        XCTAssertEqual(dLayout.key(col: 0, row: 2)?.midi, 62)
        XCTAssertTrue(dLayout.keys.filter { $0.role == .root }.allSatisfy { Int($0.midi) % 12 == 2 })
        XCTAssertTrue(dLayout.keys.filter { $0.role == .fifth }.allSatisfy { Int($0.midi) % 12 == 9 })
    }

    func testGeometryEdgePaddingAndTouchOverlap() {
        let layout = HexLayout(transpose: 0)
        // Landscape iPhone viewport (e.g. 844 x 390)
        let w = 844.0, h = 390.0
        let r = HexLayout.hexRadius(width: w, height: h)
        // Diameter = 2 * r should comfortably exceed 50 pt on a landscape iPhone.
        XCTAssertGreaterThan(2 * r, 50.0)

        // Palm rejection: touches inside the 20pt left/right edge padding return nil.
        XCTAssertNil(layout.key(atX: 10, y: h / 2, width: w, height: h))
        XCTAssertNil(layout.key(atX: w - 10, y: h / 2, width: w, height: h))

        // Every hex center hits its own key.
        for k in layout.keys {
            let c = HexLayout.center(col: k.col, row: k.row, width: w, height: h)
            let hit = layout.key(atX: c.x, y: c.y, width: w, height: h)
            XCTAssertEqual(hit, k)
        }

        // Slide / glissando with 15% overlap: midpoint between two adjacent hexes
        // still resolves cleanly to one of them (no dead zone).
        let cA = HexLayout.center(col: 2, row: 2, width: w, height: h)
        let cB = HexLayout.center(col: 3, row: 2, width: w, height: h)
        let midHit = layout.key(atX: (cA.x + cB.x) / 2, y: (cA.y + cB.y) / 2, width: w, height: h)
        XCTAssertNotNil(midHit)
        XCTAssertTrue(midHit?.col == 2 || midHit?.col == 3)
    }

    func testSettingsRoundTrip() {
        let suite = "HexInstrumentTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        XCTAssertEqual(HexSettings.load(d), HexSettings())
        var s = HexSettings()
        s.transpose = -3
        s.channel = 4
        s.voice = .bell
        s.slideMode = false
        s.output = .both
        s.save(d)
        XCTAssertEqual(HexSettings.load(d), s)
    }
}

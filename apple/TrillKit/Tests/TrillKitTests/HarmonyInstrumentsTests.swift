// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial

import XCTest
@testable import TrillKit

final class HarmonyInstrumentsTests: XCTestCase {

    // MARK: - Tonnetz

    func testTonnetzLatticePitchClassesAndTriads() {
        let layout = TonnetzLayout(transpose: 0, baseOctave: 4)
        // (0,0) = C, (1,0) = G, (0,1) = E
        XCTAssertEqual(layout.node(u: 0, v: 0)?.pitchClass, 0)
        XCTAssertEqual(layout.node(u: 1, v: 0)?.pitchClass, 7)
        XCTAssertEqual(layout.node(u: 0, v: 1)?.pitchClass, 4)

        let cMajor = layout.triangles.first { $0.u == 0 && $0.v == 0 && $0.isMajor }
        XCTAssertNotNil(cMajor)
        XCTAssertEqual(cMajor?.chordName, "C")
        XCTAssertEqual(cMajor?.pitchClasses, [0, 4, 7])
    }

    func testTonnetzPLRTransformationsAreInvolutions() throws {
        let layout = TonnetzLayout(transpose: 0, baseOctave: 4)
        let cMajor = try XCTUnwrap(layout.triangles.first { $0.u == 0 && $0.v == 0 && $0.isMajor })
        let cMinor = try XCTUnwrap(layout.triangles.first { $0.u == 0 && $0.v == -1 && !$0.isMajor })
        let eMinor = try XCTUnwrap(layout.triangles.first { $0.u == 0 && $0.v == 0 && !$0.isMajor })
        let aMinor = try XCTUnwrap(layout.triangles.first { $0.u == -1 && $0.v == 0 && !$0.isMajor })

        XCTAssertEqual(cMinor.chordName, "Cm")
        XCTAssertEqual(eMinor.chordName, "Em")
        XCTAssertEqual(aMinor.chordName, "Am")

        XCTAssertEqual(cMajor.transformation(to: cMinor), .parallel)
        XCTAssertEqual(cMinor.transformation(to: cMajor), .parallel)

        XCTAssertEqual(cMajor.transformation(to: eMinor), .leadingTone)
        XCTAssertEqual(eMinor.transformation(to: cMajor), .leadingTone)

        XCTAssertEqual(cMajor.transformation(to: aMinor), .relative)
        XCTAssertEqual(aMinor.transformation(to: cMajor), .relative)
    }

    func testTonnetzHitTestingNodeAndTriangle() throws {
        let layout = TonnetzLayout(transpose: 0, baseOctave: 4)
        let cNode = try XCTUnwrap(layout.node(u: 0, v: 0))
        let cMajor = try XCTUnwrap(layout.triangles.first { $0.u == 0 && $0.v == 0 && $0.isMajor })

        for (w, h) in [(390.0, 740.0), (844.0, 340.0)] {
            let np = layout.position(u: cNode.u, v: cNode.v, width: w, height: h)
            XCTAssertEqual(layout.hitTest(x: np.x, y: np.y, width: w, height: h), .node(cNode))

            let cp = layout.centroid(of: cMajor, width: w, height: h)
            XCTAssertEqual(layout.hitTest(x: cp.x, y: cp.y, width: w, height: h), .triangle(cMajor))
        }
    }

    func testTonnetzSmoothVoiceLeadingPreservesTwoCommonTones() throws {
        let layout = TonnetzLayout(transpose: 0, baseOctave: 4)
        let cMajor = try XCTUnwrap(layout.triangles.first { $0.u == 0 && $0.v == 0 && $0.isMajor })
        let eMinor = try XCTUnwrap(layout.triangles.first { $0.u == 0 && $0.v == 0 && !$0.isMajor })

        let voiced = TonnetzLayout.smoothVoiceLeading(from: cMajor.midiNotes, to: eMinor, baseOctave: 4)
        let common = Set(cMajor.midiNotes).intersection(Set(voiced))
        XCTAssertEqual(common.count, 2)
        XCTAssertEqual(Set(voiced.map { Int($0) % 12 }), [4, 7, 11])
    }

    // MARK: - Cube Dance

    func testCubeDanceGraphTopology() {
        let g = CubeDanceGraph.shared
        XCTAssertEqual(g.nodes.count, 28)
        XCTAssertEqual(g.edges.count, 48)

        let majors = g.nodes.filter { $0.quality == .major }
        let minors = g.nodes.filter { $0.quality == .minor }
        let augs = g.nodes.filter { $0.quality == .augmented }
        XCTAssertEqual(majors.count, 12)
        XCTAssertEqual(minors.count, 12)
        XCTAssertEqual(augs.count, 4)

        for n in majors + minors {
            XCTAssertEqual(g.neighbors(of: n.id).count, 3, "Expected degree 3 for \(n.label)")
        }
        for n in augs {
            XCTAssertEqual(g.neighbors(of: n.id).count, 6, "Expected degree 6 for \(n.label)")
        }
    }

    func testCubeDanceSingleSemitoneEdgesAndClockDirection() throws {
        let g = CubeDanceGraph.shared
        let cMaj = try XCTUnwrap(g.node(id: "M0"))
        let cMin = try XCTUnwrap(g.node(id: "m0"))
        let eMin = try XCTUnwrap(g.node(id: "m4"))
        let cAug = try XCTUnwrap(g.node(id: "A0"))

        let stepP = try XCTUnwrap(g.voiceLeadingStep(from: cMaj, to: cMin))
        XCTAssertEqual(stepP.operationLabel, "P")
        XCTAssertEqual(stepP.semitoneDelta, -1)
        XCTAssertEqual(stepP.fromPitchClass, 4)
        XCTAssertEqual(stepP.toPitchClass, 3)

        let stepL = try XCTUnwrap(g.voiceLeadingStep(from: cMaj, to: eMin))
        XCTAssertEqual(stepL.operationLabel, "L")
        XCTAssertEqual(stepL.semitoneDelta, -1)
        XCTAssertEqual(stepL.fromPitchClass, 0)
        XCTAssertEqual(stepL.toPitchClass, 11)

        let stepAug = try XCTUnwrap(g.voiceLeadingStep(from: cMaj, to: cAug))
        XCTAssertEqual(stepAug.operationLabel, "Aug")
        XCTAssertEqual(stepAug.semitoneDelta, 1)
        XCTAssertEqual(stepAug.fromPitchClass, 7)
        XCTAssertEqual(stepAug.toPitchClass, 8)
    }

    func testCubeDanceSmoothVoicingAndHitTest() throws {
        let g = CubeDanceGraph.shared
        let cMaj = try XCTUnwrap(g.node(id: "M0"))
        let cAug = try XCTUnwrap(g.node(id: "A0"))
        let start = g.defaultVoicing(for: cMaj, baseOctave: 4)
        let next = g.smoothVoicing(for: cAug, previousNode: cMaj, previousMIDI: start, baseOctave: 4)

        XCTAssertEqual(Set(start).intersection(Set(next)).count, 2)
        XCTAssertEqual(Set(next.map { Int($0) % 12 }), [0, 4, 8])

        // Hit-test every single node in both portrait and landscape
        for (w, h) in [(390.0, 740.0), (844.0, 340.0)] {
            for n in g.nodes {
                let p = g.position(for: n, width: w, height: h)
                XCTAssertEqual(g.node(atX: p.x, y: p.y, width: w, height: h)?.id, n.id)
            }
        }
    }
}

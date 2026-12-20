// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import ChibbyCore

final class AssignmentBuilderTests: XCTestCase {

    func testStandardSequenceContainsTenFunctionsAndSeventeenColors() {
        let sequence = AssignmentBuilder.standardSequence()
        XCTAssertEqual(27, sequence.count)

        var hid: [FunctionId] = []
        var plain: [FunctionId] = []
        var colors = 0
        for record in sequence {
            switch record {
            case .functionHid(_, let f, _, _, _): hid.append(f)
            case .function(_, let f, _): plain.append(f)
            case .color: colors += 1
            case .endAssignment: XCTFail("end sentinel must not be part of the batch")
            }
        }
        XCTAssertEqual([.volumeUp, .volumeDown], hid)
        XCTAssertEqual(8, plain.count)
        XCTAssertEqual(Set(FunctionId.allCases), Set(hid + plain))
        XCTAssertEqual(17, colors)
    }

    func testPureWhiteAndPureBlackAreNotRegistered() {
        let colors: [ColorId] = AssignmentBuilder.standardSequence().compactMap {
            if case .color(_, let id, _) = $0 { return id }
            return nil
        }
        XCTAssertFalse(colors.contains(.pureWhite))
        XCTAssertFalse(colors.contains(.pureBlack))
        XCTAssertEqual(Array(ColorId.allCases.dropFirst(2)), colors)
        XCTAssertTrue(colors.allSatisfy { $0.id <= 18 })
    }

    func testWithoutColorsOnlyTenFunctions() {
        let sequence = AssignmentBuilder.standardSequence(includeColors: false)
        XCTAssertEqual(10, sequence.count)
    }

    func testRequestIdsAreSequentialStartingAtOne() {
        let ids = AssignmentBuilder.standardSequence().compactMap { $0.requestId?.intValue }
        XCTAssertEqual(Array(1...27), ids)
    }

    func testDefaultPaletteBytesRecordForRecord() {
        let bytes = AssignmentBuilder.standardSequence().map { $0.encode() }
        XCTAssertEqual([1, 0, 1, 5, 1, 7, 0x80, 0], bytes[0])
        XCTAssertEqual([1, 0, 2, 6, 1, 7, 0x81, 0], bytes[1])
        XCTAssertEqual([1, 0, 3, 1, 2], bytes[2])
        XCTAssertEqual([1, 0, 10, 10, 2], bytes[9])
        XCTAssertEqual([2, 0, 11, 2, 0xD6, 0x47, 0x47], bytes[10])
        XCTAssertEqual([2, 0, 27, 18, 0x27, 0x27, 0x27], bytes[26])
    }

    func testPaletteOverrideReplacesOnlyThatSlot() {
        let theme = RGB(1, 2, 3)
        let plain = AssignmentBuilder.standardSequence()
        let themed = AssignmentBuilder.standardSequence(palette: [.orange: theme])
        XCTAssertEqual(27, themed.count)
        for (index, pair) in zip(plain, themed).enumerated() {
            if index == 22 { // orange is slot 14, the 23rd record
                XCTAssertEqual([2, 0, 23, 14, 1, 2, 3], pair.1.encode())
            } else {
                XCTAssertEqual(pair.0, pair.1)
            }
        }
    }

    func testOverridesForFixedColoursAreIgnored() {
        let sequence = AssignmentBuilder.standardSequence(palette: [.pureWhite: RGB(9, 9, 9), .pureBlack: RGB(9, 9, 9)])
        XCTAssertEqual(AssignmentBuilder.standardSequence(), sequence)
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import XCTest
@testable import ChibbyCore

final class VehicleInformationTests: XCTestCase {

    // MARK: SwitchType / DestinationId

    func testSwitchTypeMappings() {
        XCTAssertEqual(.reserved, SwitchType.fromCode(0x00))
        XCTAssertEqual(.typeA, SwitchType.fromCode(0x01))
        XCTAssertEqual(.typeB, SwitchType.fromCode(0x02))
        XCTAssertEqual(.unknown, SwitchType.fromCode(0xFF))
        XCTAssertEqual(.unknown, SwitchType.fromCode(0x03))
        XCTAssertEqual(.unknown, SwitchType.fromCode(99))
        XCTAssertEqual([0x00, 0x01, 0x02, 0xFF], SwitchType.allCases.map(\.code))
    }

    func testDestinationEdgesAndEurope() {
        XCTAssertEqual(.defaultMarket, DestinationId.fromCode(0))
        XCTAssertEqual(.eu, DestinationId.fromCode(1))
        XCTAssertEqual(.peru, DestinationId.fromCode(34))
        XCTAssertEqual("ED", DestinationId.eu.regionCode)
        XCTAssertEqual(.euType2, DestinationId.fromCode(18))
        XCTAssertEqual("ED2", DestinationId.euType2.regionCode)
        XCTAssertEqual(.germany, DestinationId.fromCode(0x02))
        XCTAssertEqual(.france, DestinationId.fromCode(0x03))
        XCTAssertEqual(.japan, DestinationId.fromCode(0x06))
    }

    func testDestinationRegionCodes() {
        XCTAssertEqual("G", DestinationId.germany.regionCode)
        XCTAssertEqual("F", DestinationId.france.regionCode)
        XCTAssertEqual("A", DestinationId.america.regionCode)
        XCTAssertEqual("J", DestinationId.japan.regionCode)
        XCTAssertEqual("3LS", DestinationId.latinAmerica.regionCode)
        XCTAssertEqual("FO", DestinationId.taiwan.regionCode)
    }

    func testThirtyFiveMarketsPlusUnknown() {
        let markets = DestinationId.allCases.filter { $0 != .unknown }
        XCTAssertEqual(35, markets.count)
        XCTAssertEqual(Array(0...34), markets.map(\.code))
        XCTAssertEqual(36, DestinationId.allCases.count)
        XCTAssertEqual(.unknown, DestinationId.fromCode(0xFF))
        XCTAssertEqual(.unknown, DestinationId.fromCode(35))
        XCTAssertEqual(.unknown, DestinationId.fromCode(0x77))
    }

    // MARK: Firmware

    func testFirmwareVersion() {
        let v = FirmwareVersionParser.parse(Data([0x01, 0x04]))
        XCTAssertEqual("01", v?.major)
        XCTAssertEqual("04", v?.minor)
        XCTAssertEqual("01.04", v?.versionString)
        XCTAssertEqual("10.12", FirmwareVersionParser.parse(Data([0x0A, 0x0C]))?.versionString)
    }

    func testFirmwareVersionInvalidPayloads() {
        XCTAssertNil(FirmwareVersionParser.parse(nil))
        XCTAssertNil(FirmwareVersionParser.parse(Data()))
        XCTAssertNil(FirmwareVersionParser.parse(Data([0x01])))
    }

    // MARK: Series code

    func testSeriesCodeLittleEndian() {
        XCTAssertEqual("0536", VehicleInfoParsers.parseSeriesCode(Data([0x36, 0x05])))
        XCTAssertEqual("052B", VehicleInfoParsers.parseSeriesCode(Data([0x2B, 0x05])))
    }

    func testSeriesCodeInvalidLengths() {
        XCTAssertEqual("", VehicleInfoParsers.parseSeriesCode(nil))
        XCTAssertEqual("", VehicleInfoParsers.parseSeriesCode(Data()))
        XCTAssertEqual("", VehicleInfoParsers.parseSeriesCode(Data([0x36])))
        XCTAssertEqual("", VehicleInfoParsers.parseSeriesCode(Data([0x36, 0x05, 0x01])))
    }

    func testSeriesCodeFourUppercaseHexDigits() {
        XCTAssertEqual("000A", VehicleInfoParsers.parseSeriesCode(Data([0x0A, 0x00])))
        XCTAssertEqual("0FFF", VehicleInfoParsers.parseSeriesCode(Data([0xFF, 0x0F])))
        XCTAssertEqual("BEEF", VehicleInfoParsers.parseSeriesCode(Data([0xEF, 0xBE])))
    }

    func testSingleByte() {
        XCTAssertEqual(0, VehicleInfoParsers.parseSingleByte(nil))
        XCTAssertEqual(0, VehicleInfoParsers.parseSingleByte(Data()))
        XCTAssertEqual(0xFF, VehicleInfoParsers.parseSingleByte(Data([0xFF, 0x01])))
    }

    // MARK: Identity

    func testReadSuccessCb650r() {
        let id = VehicleIdentity.parse(
            vehicleType: Data([0x01]), displayCapability: Data([0x01, 0x02, 0x03]),
            switchType: Data([0x02]), categoryId: Data([0x01]),
            seriesCode: Data([0x36, 0x05]), destinationId: Data([0x01]))
        XCTAssertEqual(0x01, id.information.vehicleType)
        XCTAssertEqual(.typeB, id.information.switchType)
        XCTAssertEqual("0536", id.information.seriesCode)
        XCTAssertEqual(.eu, id.information.destinationId)
        XCTAssertEqual("Honda 0536", id.defaultName)
    }

    func testDefaultNames() {
        XCTAssertEqual("Honda Motorcycle", VehicleIdentity.defaultName(seriesCode: ""))
        XCTAssertEqual("Honda Motorcycle", VehicleIdentity.defaultName(seriesCode: "   "))
        XCTAssertEqual("Honda 9999", VehicleIdentity.defaultName(seriesCode: "9999"))
    }

    func testMissingCharacteristicsParseToDefaults() {
        let id = VehicleIdentity.parse(
            vehicleType: nil, displayCapability: nil, switchType: nil,
            categoryId: nil, seriesCode: nil, destinationId: nil)
        XCTAssertEqual(0, id.information.vehicleType)
        XCTAssertEqual([], id.information.displayCapability)
        XCTAssertEqual(.reserved, id.information.switchType)
        XCTAssertEqual("", id.information.seriesCode)
        XCTAssertEqual(.defaultMarket, id.information.destinationId)
        XCTAssertEqual([], id.capabilities.declaredCapabilities)
        XCTAssertFalse(id.capabilities.supportsModals)
        XCTAssertEqual("Honda Motorcycle", id.defaultName)
    }

    /// Values observed on a real 2025 PCX125.
    func testRealPcx125Values() {
        let id = VehicleIdentity.parse(
            vehicleType: Data([0x01]), displayCapability: Data([0x07]),
            switchType: Data([0x00]), categoryId: Data([0x01]),
            seriesCode: Data([0xAE, 0x05]), destinationId: Data([0x00]))
        XCTAssertEqual(
            VehicleInformation(
                vehicleType: 1, displayCapability: [0x07], switchType: .reserved,
                categoryId: 1, seriesCode: "05AE", destinationId: .defaultMarket),
            id.information)
        XCTAssertEqual([.indicator, .popUpDisplay, .mysteryBox], id.capabilities.declaredCapabilities)
        XCTAssertTrue(id.capabilities.supportsModals)
        XCTAssertTrue(id.capabilities.supportsColor)
        XCTAssertEqual("Honda 05AE", id.defaultName)
    }

    // MARK: Capabilities

    private func info(_ capability: [UInt8]) -> VehicleInformation {
        VehicleInformation(
            vehicleType: 1, displayCapability: capability, switchType: .typeB,
            categoryId: 1, seriesCode: "0583", destinationId: .eu)
    }

    func testPermissiveBaseline() {
        XCTAssertTrue(VehicleCapabilities.permissive.supportsColor)
        XCTAssertTrue(VehicleCapabilities.permissive.supportsModals)
        XCTAssertFalse(VehicleCapabilities.permissive.segmentDisplay)
    }

    func testPopUpDeclaredGivesModals() {
        let caps = VehicleCapabilities.from(info([0x07]))
        XCTAssertTrue(caps.supportsColor)
        XCTAssertTrue(caps.supportsModals)
    }

    func testLinkWithoutPopUpBitHasNoModals() {
        let caps = VehicleCapabilities.from(info([0x01]))
        XCTAssertTrue(caps.supportsColor)
        XCTAssertFalse(caps.supportsModals)
    }

    func testSegmentFlagIsKeptAsData() {
        let caps = VehicleCapabilities.from(info([0x07]), segmentDisplay: true)
        XCTAssertTrue(caps.segmentDisplay)
        XCTAssertFalse(caps.supportsColor)
        XCTAssertEqual(VehicleCapabilities.from(info([0x07])).declaredCapabilities, caps.declaredCapabilities)
    }

    func testEmptyCapabilityDeclaresNothing() {
        XCTAssertEqual([], VehicleCapabilities.declaredFrom([]))
        XCTAssertEqual([], VehicleCapabilities.declaredFrom([0x00]))
    }

    func testHardwareVector0x07() {
        let declared = VehicleCapabilities.declaredFrom([0x07])
        XCTAssertEqual([.indicator, .popUpDisplay, .mysteryBox], declared)
        XCTAssertEqual(7, declared.rawValue)
    }

    func testExtraBytesAndUnknownBitsIgnored() {
        XCTAssertEqual([.indicator, .popUpDisplay, .mysteryBox], VehicleCapabilities.declaredFrom([0x07, 0x01, 0x02]))
        XCTAssertEqual([], VehicleCapabilities.declaredFrom([0xF8]))
    }
}

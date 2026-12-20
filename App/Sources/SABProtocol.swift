import CoreBluetooth

/// Honda RoadSync ("SAB") BLE protocol constants, taken from the decompiled
/// RoadSync Android app 26.8.10 (com.honda.ms.dm.sab.entity.SAB). See FINDINGS.txt.
enum SAB {
    enum Security {
        static let service = CBUUID(string: "592C1017-9C7B-4A35-ABA6-F268592FB8FC")
        static let controlPoint = CBUUID(string: "4FA28B27-6938-48F8-980E-7C7C9ACC6C1E")
        static let dataSource = CBUUID(string: "EBB3656F-03A5-44CE-A22C-70CFCCF5E247")
        static let status = CBUUID(string: "A65B7152-589E-4933-A426-8F729BFAD439")

        static let secureExchange: UInt8 = 0x02
        static let validation: UInt8 = 0x03
    }

    enum DataCommunication {
        static let service = CBUUID(string: "8536E103-6771-4D4B-9702-287CB5E1340F")
        static let controlPoint = CBUUID(string: "D2E23443-F1AD-4293-A70B-A9FD163F7B00")
        static let drivingInfo = CBUUID(string: "BB1D5836-BF35-11ED-AFA1-0242AC120002")
        static let functionSource = CBUUID(string: "6C060578-D1D9-460A-B86F-EB97F01B2227")
    }

    enum Assignment {
        static let service = CBUUID(string: "F0746E98-61D6-4570-BE7E-7635C65C21CB")
        static let control = CBUUID(string: "4F5FBE6B-474B-4820-833F-95BFBF525D9F")
    }

    enum VehicleInformation {
        static let service = CBUUID(string: "4D87B1EA-528B-4798-B002-E2E1442A2E86")
        static let characteristics: [(CBUUID, String)] = [
            (CBUUID(string: "5738696D-45B3-475F-81D8-CC685D56EC18"), "VehicleType"),
            (CBUUID(string: "0AD39E0B-B78D-4252-9917-1AA31A915DA7"), "DisplayCapability"),
            (CBUUID(string: "DDD14E97-636D-4338-A798-94CF7CE13667"), "SwitchType"),
            (CBUUID(string: "3F033888-0211-472E-9405-6525D4E4DDC7"), "CategoryId"),
            (CBUUID(string: "5074E0E8-006F-41AC-AA0F-DE6E4649A830"), "SeriesCode"),
            (CBUUID(string: "55F7910B-8CDA-458B-9B54-8A7DA8CD79D4"), "DestinationId"),
        ]
    }

    /// Firmware update service. Never written to.
    static let dfuService = CBUUID(string: "0EA1BD92-5C48-41AD-9B8F-70DA1BD08F35")

    static let customServices: [CBUUID] = [
        Security.service, DataCommunication.service, Assignment.service, VehicleInformation.service,
    ]

    static func name(of uuid: CBUUID) -> String {
        switch uuid {
        case Security.service: return "Security"
        case Security.controlPoint: return "Security.ControlPoint"
        case Security.dataSource: return "Security.DataSource"
        case Security.status: return "Security.Status"
        case DataCommunication.service: return "Data"
        case DataCommunication.controlPoint: return "Data.ControlPoint"
        case DataCommunication.drivingInfo: return "Data.DrivingInfo"
        case DataCommunication.functionSource: return "Data.Buttons"
        case Assignment.service: return "Assignment"
        case Assignment.control: return "Assignment.Control"
        case VehicleInformation.service: return "VehicleInfo"
        case dfuService: return "DFU (firmware)"
        default:
            return VehicleInformation.characteristics.first { $0.0 == uuid }.map { "VehicleInfo.\($0.1)" }
                ?? uuid.uuidString
        }
    }
}

/// One byte per handlebar press on Data.Buttons (same values as `FunctionId`).
enum ButtonFunction: UInt8, CaseIterable {
    case previous = 1, next, back, select, volumeUp, volumeDown, volumeMute, menu, modeSAB, modeHU

    var label: String {
        switch self {
        case .previous: return "Previous"
        case .next: return "Next"
        case .back: return "Back"
        case .select: return "Select"
        case .volumeUp: return "Volume +"
        case .volumeDown: return "Volume −"
        case .volumeMute: return "Mute"
        case .menu: return "Menu"
        case .modeSAB: return "Mode: phone screen"
        case .modeHU: return "Mode: bike screen"
        }
    }

    var symbol: String {
        switch self {
        case .previous: return "backward.fill"
        case .next: return "forward.fill"
        case .back: return "arrow.uturn.backward"
        case .select: return "circle.inset.filled"
        case .volumeUp: return "speaker.plus.fill"
        case .volumeDown: return "speaker.minus.fill"
        case .volumeMute: return "speaker.slash.fill"
        case .menu: return "line.3.horizontal"
        case .modeSAB: return "iphone"
        case .modeHU: return "gauge.with.dots.needle.67percent"
        }
    }
}

extension Data {
    var hex: String { map { String(format: "%02X", $0) }.joined(separator: " ") }
}

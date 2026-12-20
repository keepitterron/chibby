// SPDX-License-Identifier: GPL-3.0-or-later

/// Destination market reported by the DestinationId characteristic: a catalogue of 35 markets,
/// not a set of continents.
public enum DestinationId: Int, CaseIterable, Sendable {
    case defaultMarket = 0
    case eu = 1
    case germany = 2
    case france = 3
    case america = 4
    case california = 5
    case japan = 6
    case australia = 7
    case brazil = 8
    case mexico = 9
    case southKorea = 10
    case canada = 11
    case switzerland = 12
    case thailand = 13
    case china = 14
    case indonesia = 15
    case india = 16
    case vietnam = 17
    case euType2 = 18
    case franceType2 = 19
    case germanyType2 = 20
    case japanType2 = 21
    case latinAmerica = 22
    case cambodia = 23
    case malaysia = 24
    case myanmar = 25
    case singapore = 26
    case russia = 27
    case taiwan = 28
    case hongKong = 29
    case gulfCountries = 30
    case philippines = 31
    case laos = 32
    case turkey = 33
    case peru = 34
    /// The wire sentinel, 0xFF, and the fallback for any code outside the catalogue.
    case unknown = 0xFF

    /// The byte the characteristic carries.
    public var code: Int { rawValue }

    /// The suffix Honda prints on the model plate (`ED` for Europe, `G` for Germany, ...).
    public var regionCode: String {
        switch self {
        case .defaultMarket: return "DEFAULT"
        case .eu: return "ED"
        case .germany: return "G"
        case .france: return "F"
        case .america: return "A"
        case .california: return "AC"
        case .japan: return "J"
        case .australia: return "U"
        case .brazil: return "BR"
        case .mexico: return "MX"
        case .southKorea: return "KO"
        case .canada: return "CM"
        case .switzerland: return "SW"
        case .thailand: return "TH"
        case .china: return "CH"
        case .indonesia: return "IN"
        case .india: return "ID"
        case .vietnam: return "V"
        case .euType2: return "ED2"
        case .franceType2: return "F2"
        case .germanyType2: return "G2"
        case .japanType2: return "J2"
        case .latinAmerica: return "3LS"
        case .cambodia: return "CA"
        case .malaysia: return "MA"
        case .myanmar: return "MM"
        case .singapore: return "SI"
        case .russia: return "RU"
        case .taiwan: return "FO"
        case .hongKong: return "HK"
        case .gulfCountries: return "GS"
        case .philippines: return "PH"
        case .laos: return "LO"
        case .turkey: return "TU"
        case .peru: return "PE"
        case .unknown: return "UNKNOWN"
        }
    }

    /// Maps a wire byte to a market; codes outside the catalogue read as ``unknown``.
    public static func fromCode(_ code: Int) -> DestinationId {
        DestinationId(rawValue: code) ?? .unknown
    }
}

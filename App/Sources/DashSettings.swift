import ChibbyCore
import Foundation
import SwiftUI

/// Things that write new kinds of data into the dash, switched on one at a time after a
/// bike test. Colour slots above 18 once left a Bluetooth unit unable to show the phone screen
/// until the pairing was deleted and redone; ChibbyCore's `ColorId` stops at 18.
enum Features {
    /// Draw the music screen on the dash while it is in phone mode.
    static let drawOnDash = true
    /// Put the user's colour into the orange slots instead of RoadSync's orange.
    static let customColours = false
}

/// User theme: one accent colour, with darker and lighter variants derived from it.
struct Theme: Equatable {
    var red: Double, green: Double, blue: Double

    static let honda = Theme(red: 0.80, green: 0.08, blue: 0.12)

    var color: Color { Color(red: red, green: green, blue: blue) }

    init(red: Double, green: Double, blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }

    #if canImport(UIKit)
    init(_ color: Color) {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Double(r), green: Double(g), blue: Double(b))
    }
    #endif

    private func rgb(_ transform: (Double) -> Double) -> [UInt8] {
        [red, green, blue].map { UInt8(max(0, min(255, (transform($0) * 255).rounded()))) }
    }

    /// The accent colour as palette overrides for the three orange slots the music screen uses.
    var slots: [ColorId: RGB] {
        func rgb(_ c: [UInt8]) -> RGB { RGB(c[0], c[1], c[2]) }
        return [.orangeLight: rgb(light), .orange: rgb(main), .orangeDark: rgb(dark)]
    }
    var main: [UInt8] { rgb { $0 } }
    var dark: [UInt8] { rgb { $0 * 0.35 } }
    var light: [UInt8] { rgb { $0 + (1 - $0) * 0.35 } }

    // Persistence
    private static let key = "dashTheme"
    static func load() -> Theme {
        guard let values = UserDefaults.standard.array(forKey: key) as? [Double], values.count == 3 else { return .honda }
        return Theme(red: values[0], green: values[1], blue: values[2])
    }
    func save() { UserDefaults.standard.set([red, green, blue], forKey: Theme.key) }
}

import SwiftUI
import UIKit

/// Sally's colour tokens: road sign sheeting plus the surfaces it sits on.
///
/// Every colour is flat and opaque. Colour always carries meaning:
/// - `signGreen` is only ever "go here, this far" (the sign board and the Go control).
/// - `signBlue` is only ever a service pictogram tile.
/// - `signYellow` and `signRed` are only ever status.
///
/// Surface tokens resolve per colour scheme, so views never branch on `colorScheme`.
extension Color {
    // MARK: Sign sheeting (same in both schemes, like a real sign)

    /// Direction and distance. The sign board and the Go control, nothing else.
    static let signGreen = Color(hex: 0x0A6A45)
    /// Motorist services. Pictogram tiles only.
    static let signBlue = Color(hex: 0x0F5FA8)
    /// Scenic and DOC.
    static let signBrown = Color(hex: 0x6F4A2A)
    /// Caution: closing soon, members only, self-contained only.
    static let signYellow = Color(hex: 0xF7C600)
    /// Closed, not allowed.
    static let signRed = Color(hex: 0xC8102E)
    /// Sign legend and keylines.
    static let signWhite = Color(hex: 0xF6F7F4)
    /// Legend on yellow.
    static let signBlack = Color(hex: 0x14171A)

    /// Secondary legend on the green board. A solid tint, not white at reduced opacity,
    /// so the sign stays flat sheeting.
    static let signGreenLegendSecondary = Color(hex: 0xB4D3C4)
    /// Secondary legend on a blue service sign, solid for the same reason.
    static let signBlueLegendSecondary = Color(hex: 0xC8D9E5)
    /// Divider rule between destinations on the green board.
    static let signGreenRule = Color(hex: 0x3D8866)

    // MARK: Surfaces (resolve per scheme)

    /// Screen background. Asphalt at night, concrete by day.
    static let surface = Color(light: 0xE8E9E5, dark: 0x1B1D1F)
    /// Cards and grouped content.
    static let surfaceRaised = Color(light: 0xFFFFFF, dark: 0x25282B)
    /// Pressed state for rows on raised surfaces.
    static let surfacePressed = Color(light: 0xF0F1EE, dark: 0x2E3134)
    /// Hairlines and card borders. The road edge.
    static let hairline = Color(light: 0xCFD2CD, dark: 0x3A3E42)
    /// Primary text.
    static let ink = Color(light: 0x14171A, dark: 0xF2F3F0)
    /// Secondary text.
    static let inkSecondary = Color(light: 0x596066, dark: 0xA6ABAF)
    /// Tertiary marks: elapsed daylight, inactive dashes. Decorative only, never text.
    static let inkFaint = Color(light: 0xB9BDB8, dark: 0x4A4F54)
}

extension Color {
    /// Opaque sRGB colour from a 0xRRGGBB literal.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }

    /// A colour that resolves to `light` or `dark` with the trait environment.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

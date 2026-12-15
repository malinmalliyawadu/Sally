import SwiftUI
import UIKit

/// Sally's inks. Every poster is keyed to one deep ink and printed on one paper; everything
/// the app draws on top of the art uses the same few, flat and opaque. No gradients, no
/// translucency.
///
/// - `flame` is only ever the action: Directions, and the selected thing on the map.
/// - `clay` is only ever closed or not allowed, and always beside an icon and words.
/// - `bush` is only ever good news: open, free.
/// - Scene inks (sky, land, water, snow) belong to `LandLight`, not here.
///
/// Surface tokens resolve per colour scheme, so views never branch on `colorScheme`.
extension Color {
    // MARK: Ink and paper (the same in both schemes, like a print)

    /// The deep blue-green every poster is keyed to.
    static let keyInk = Color(hex: 0x143B4E)
    /// Pressed and raised areas on `keyInk`.
    static let keyInkRaised = Color(hex: 0x1F4D62)
    /// Rules on `keyInk`.
    static let keyInkRule = Color(hex: 0x33606F)
    /// Unprinted stock: text on ink, panels on art, poster borders.
    static let paper = Color(hex: 0xFFF6E2)
    /// Secondary text on `keyInk`, 7:1.
    static let paperDim = Color(hex: 0xB9CDD0)
    /// Secondary text on `paper`, 5:1.
    static let inkDim = Color(hex: 0x4E6A75)
    /// Rules on `paper`.
    static let paperRule = Color(hex: 0xE4D8BC)
    /// The one action colour. `paper` on it is 4.7:1.
    static let flame = Color(hex: 0xC93D1B)
    /// Light: sunset, lamps, the current thing, cautions on ink.
    static let sunlight = Color(hex: 0xF7C873)
    /// Open, free, good to go.
    static let bush = Color(hex: 0x1E5A45)
    /// `bush` as text or a glyph on `keyInk`.
    static let bushOnInk = Color(hex: 0x8FD3A6)
    /// Closed, not allowed.
    static let clay = Color(hex: 0xA8371F)

    // MARK: Screens that are not art (resolve per scheme)

    /// Screen background: paper stock by day, deep ink by night.
    static let ground = Color(light: 0xF6EAD0, dark: 0x0C2634)
    /// Grouped content on `ground`.
    static let panel = Color(light: 0xFFF9EB, dark: 0x143B4E)
    /// A pressed row on `panel`.
    static let panelPressed = Color(light: 0xF3E6C8, dark: 0x1F4D62)
    /// Rules and panel edges.
    static let rule = Color(light: 0xE1D3B3, dark: 0x2A5263)
    /// Marks that need to show but are not text.
    static let ruleStrong = Color(light: 0xB9AB8A, dark: 0x4A7080)
    static let textPrimary = Color(light: 0x143B4E, dark: 0xFFF6E2)
    static let textSecondary = Color(light: 0x4A6470, dark: 0xB9CDD0)
    /// Good news as text or a glyph on `ground` and `panel`.
    static let textGood = Color(light: 0x1E5A45, dark: 0x8FD3A6)
    /// Closed or not allowed as text or a glyph on `ground` and `panel`.
    static let textBad = Color(light: 0xA8371F, dark: 0xFF9C7D)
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
    ///
    /// Nonisolated: SwiftUI resolves colours on its render thread during asynchronous
    /// updates (scrolling, animations), so the provider must not assert the main actor.
    nonisolated init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { @Sendable traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

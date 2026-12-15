import SwiftUI
import UIKit

/// Spacing scale on a 4 pt grid. Use these instead of literals so screens share one rhythm.
enum Space {
    /// 2 pt. Between a numeral and its unit.
    static let hair: CGFloat = 2
    /// 4 pt.
    static let xxs: CGFloat = 4
    /// 8 pt. Inside chips and plates, between stacked lines.
    static let xs: CGFloat = 8
    /// 12 pt. Between a tile and its text.
    static let sm: CGFloat = 12
    /// 16 pt. Card padding, row padding.
    static let md: CGFloat = 16
    /// 20 pt. Screen margins.
    static let screen: CGFloat = 20
    /// 24 pt. Between a section header and the previous block.
    static let lg: CGFloat = 24
    /// 32 pt. Between major blocks.
    static let xl: CGFloat = 32
}

/// Corner radii. Nested shapes subtract their inset so curves stay concentric, as a sign's
/// keyline follows the panel edge.
enum Radius {
    /// Sign board panel.
    static let board: CGFloat = 20
    /// Keyline inset from a board or tile edge.
    static let keylineInset: CGFloat = 5
    /// Keyline stroke width on the board.
    static let keylineWidth: CGFloat = 2.5
    /// Cards on quiet surfaces.
    static let card: CGFloat = 16
    /// Status plates and chips.
    static let plate: CGFloat = 6
    /// The radius for a shape inset by `inset` inside one with radius `outer`.
    static func concentric(_ outer: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, outer - inset)
    }
}

/// Minimum hit target, from the HIG.
enum HitTarget {
    static let minimum: CGFloat = 44
}

/// Light, purposeful haptics. Fire on the same frame as the visual change they confirm.
enum Haptics {
    /// A row or button was pressed.
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Something was committed: saved, logged, directions opened.
    static func commit() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// A selection changed: a picker, a segmented choice.
    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

import SwiftUI

/// Every button in Sally is Liquid Glass. A face is glass in the shape of the button, tinted
/// with the ink that says what it does: flame for Directions, ink for a screen's main action,
/// sunlight for the chosen lens. Quiet buttons are untinted glass, so whatever is behind them
/// shows through.
///
/// Rows and cards that open something are not buttons in this sense: they stay flat.
///
/// ```swift
/// Button { ... } label: {
///     Text("Choose files").padding().glassFace(.keyInk, in: .capsule)
/// }
/// .buttonStyle(.glassPress)
/// ```
extension View {
    /// Lays this button face on interactive Liquid Glass in `shape`, tinted with `tint`, or
    /// clear when `tint` is nil. The glass answers the press itself, so pair it with
    /// `.buttonStyle(.glassPress)` rather than `.pressable`.
    func glassFace(_ tint: Color? = nil, in shape: some Shape) -> some View {
        glassEffect(.regular.tint(tint).interactive(), in: shape)
    }
}

/// Button style for a `glassFace`: a light haptic on touch down and nothing else, because the
/// interactive glass already swells and lights under the finger. Under Reduce Motion the glass
/// stays still, so the face dims a little instead.
struct GlassPressStyle: ButtonStyle {
    var haptic = true

    func makeBody(configuration: Configuration) -> some View {
        GlassPressBody(configuration: configuration, haptic: haptic)
    }

    private struct GlassPressBody: View {
        let configuration: Configuration
        let haptic: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
                .onChange(of: configuration.isPressed) { _, pressed in
                    if pressed && haptic { Haptics.tap() }
                }
        }
    }
}

extension ButtonStyle where Self == GlassPressStyle {
    /// A light haptic on press, for a button whose face is `glassFace`.
    static var glassPress: GlassPressStyle { GlassPressStyle() }
}

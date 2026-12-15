import SwiftUI

/// Motion tokens. Motion answers an action or shows a change; the only unprompted motion in
/// the app is the sign board's first appearance (`SignBoard` with `introPlayed: false`).
///
/// - Springs for anything a finger starts, 150 to 300 ms, critically damped by default.
/// - Exits are faster than entrances.
/// - Under Reduce Motion, use `Motion.adaptive(_:reduceMotion:)`: positional motion becomes
///   a short crossfade.
enum Motion {
    /// Press feedback: scale 0.97 on touch down.
    static let press = Animation.spring(duration: 0.16, bounce: 0)
    /// Release back to rest, a touch slower than the press so it reads as settling.
    static let release = Animation.spring(duration: 0.26, bounce: 0)
    /// State changes the user caused: toggles, expanding, a status plate swapping.
    static let change = Animation.spring(duration: 0.28, bounce: 0)
    /// Something entering.
    static let enter = Animation.spring(duration: 0.3, bounce: 0)
    /// Something leaving: faster than it came in.
    static let exit = Animation.easeOut(duration: 0.18)
    /// Numerals rolling to a new distance.
    static let numeral = Animation.spring(duration: 0.35, bounce: 0)
    /// Crossfade used in place of positional motion under Reduce Motion.
    static let crossfade = Animation.easeInOut(duration: 0.2)

    /// Scale applied while pressed.
    static let pressedScale: CGFloat = 0.97

    // MARK: The one orchestrated moment

    /// Board panel settling in.
    static let boardSettle = Animation.spring(duration: 0.5, bounce: 0)
    /// Each board row settles with this spring...
    static let rowSettle = Animation.spring(duration: 0.42, bounce: 0)
    /// ...staggered by this much, as specified in the brief.
    static let rowStagger: Double = 0.04
    /// Delay before the headlight sweep, so it crosses a settled sign.
    static let sweepDelay: Double = 0.42
    /// Time for the highlight to cross the board.
    static let sweepDuration: Double = 1.05

    /// `animation`, or a crossfade when Reduce Motion is on.
    static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? crossfade : animation
    }
}

/// Button style for anything pressable: scales to 0.97 on touch down with a light haptic,
/// springs back on release. Pass a `pressedFill` to also darken the background one step.
struct PressableStyle: ButtonStyle {
    var haptic = true

    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, haptic: haptic)
    }

    private struct PressableBody: View {
        let configuration: Configuration
        let haptic: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? Motion.pressedScale : 1)
                .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
                .animation(configuration.isPressed ? Motion.press : Motion.release, value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { _, pressed in
                    if pressed && haptic { Haptics.tap() }
                }
        }
    }
}

extension ButtonStyle where Self == PressableStyle {
    /// Scale 0.97 and a light haptic on press. The house style for custom controls.
    static var pressable: PressableStyle { PressableStyle() }
}

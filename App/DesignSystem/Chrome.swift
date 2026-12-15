import SwiftUI
import UIKit

/// Screen titles set by the system navigation bar ("Search", "Settings", "Diesel log") in
/// the same Overpass legend as the custom `ScreenTitle`s, so every title in the app reads as
/// one sign family.
///
/// Call `NavigationBarStyle.install()` once at launch, before the first bar is made. It
/// sets only the title fonts on the appearance proxy; bar backgrounds keep their native
/// iOS 26 material. Sizes follow the Dynamic Type setting at launch.
enum NavigationBarStyle {
    static func install() {
        let large = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: font(weight: SignType.title.weight, size: SignType.title.baseSize))
        let inline = UIFontMetrics(forTextStyle: .headline).scaledFont(for: font(weight: 700, size: 17))
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: large, .kern: SignType.title.tracking]
        bar.titleTextAttributes = [.font: inline]
    }

    private static func font(weight: CGFloat, size: CGFloat) -> UIFont {
        SignFontCache.ctFont(weight: weight, size: size) as UIFont
    }
}

/// A solid surface-coloured band behind the status bar and the navigation bar, for every
/// scrolling screen. iOS 26 navigation bars are transparent and Now and Saved hide theirs,
/// so without it content scrolls visibly under the clock and the floating back button. The
/// band fills everything above the scroll view's safe area (status bar only on a screen with
/// a hidden bar; status bar plus bar on a screen with one) and a hairline appears under it
/// once content has scrolled beneath, like a road edge. The bar's own controls and title draw
/// on top. No blur on content.
///
/// Apply it to the `ScrollView`, `List` or `Form` itself:
/// ```swift
/// ScrollView { ... }.scrollEdgeBacking()
/// ```
struct ScrollEdgeBacking: ViewModifier {
    @State private var scrolled = false
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content
            // A visible bar: solid surface behind its title and buttons.
            .toolbarBackground(Color.surface, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 2
            } action: { _, isScrolled in
                scrolled = isScrolled
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.hairline)
                    .frame(height: 1 / displayScale)
                    .opacity(scrolled ? 1 : 0)
                    .animation(Motion.change, value: scrolled)
                    .background(alignment: .bottom) {
                        Color.surface.ignoresSafeArea(edges: .top).frame(height: 0)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    /// See `ScrollEdgeBacking`.
    func scrollEdgeBacking() -> some View {
        modifier(ScrollEdgeBacking())
    }
}

import SwiftUI

extension View {
    /// The navigation bar title in Gabarito, like every other title in the app. Use it in
    /// place of `navigationTitle`, which the system sets in its own face; that name still
    /// reaches the back button and VoiceOver.
    ///
    /// ```swift
    /// SearchBrowse().barTitle("Search", large: true)
    /// ```
    func barTitle(_ title: String, large: Bool = false) -> some View {
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if large {
                    // The system keeps its own face for large titles, so the bar carries an
                    // empty title and the word itself sits at the leading edge.
                    ToolbarItem(placement: .title) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                    ToolbarItem(placement: .topBarLeading) { titleText(title, .title) }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .title) { titleText(title, .label) }
                }
            }
    }

    private func titleText(_ title: String, _ style: Lettering) -> some View {
        Text(title)
            .lettering(style)
            .foregroundStyle(Color.textPrimary)
            .fixedSize()
            .artTypeLimit()
            .accessibilityAddTraits(.isHeader)
    }
}

/// A solid surface-coloured band behind the status bar and the navigation bar, for every
/// scrolling screen. iOS 26 navigation bars are transparent and some screens hide theirs,
/// so without it content scrolls visibly under the clock and the floating back button. The
/// band fills everything above the scroll view's safe area (status bar only on a screen with
/// a hidden bar; status bar plus bar on a screen with one) and a rule appears under it
/// once content has scrolled beneath. The bar's own controls and title draw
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
            .toolbarBackground(Color.ground, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 2
            } action: { _, isScrolled in
                scrolled = isScrolled
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.rule)
                    .frame(height: 1 / displayScale)
                    .opacity(scrolled ? 1 : 0)
                    .animation(Motion.change, value: scrolled)
                    .background(alignment: .bottom) {
                        Color.ground.ignoresSafeArea(edges: .top).frame(height: 0)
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

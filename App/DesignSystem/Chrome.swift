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

/// The system's soft scroll edge, top and bottom, for every scrolling screen: content that
/// scrolls under the navigation bar, the status bar or a `safeAreaBar` fades and blurs away
/// beneath it, and at rest, with nothing underneath, there is nothing there at all. The bars
/// themselves stay clear, so the glass buttons sit straight on the screen.
///
/// Apply it to the `ScrollView`, `List` or `Form` itself:
/// ```swift
/// ScrollView { ... }.softScrollEdges()
/// ```
extension View {
    func softScrollEdges() -> some View {
        scrollEdgeEffectStyle(.soft, for: .all)
    }
}

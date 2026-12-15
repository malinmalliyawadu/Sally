import SallyCore
import SwiftUI

/// Nothing of his yet: how places get here, and the import.
struct SavedNothingYet: View {
    let importLists: () -> Void

    var body: some View {
        VStack(spacing: Space.md) {
            SprinterMark(width: 150)
            EmptyState(
                symbol: "bookmark",
                title: "Nothing of yours yet",
                message: "Save places from their detail screen, or bring in your Google Maps lists. Sally then shows the ones near wherever you are.",
                actionTitle: "Import from Google Maps",
                action: importLists
            )
            .padding(.vertical, -Space.lg)
        }
        .padding(.vertical, Space.lg)
        .frame(maxWidth: .infinity)
    }
}

/// The list came out empty: no match for the search, nothing within the cut-off, or nothing
/// in the chosen list here. Each says so and offers the one way forward.
struct SavedNoResult: View {
    let listing: SavedListing
    let scope: SavedScope
    let list: String?
    let clearQuery: () -> Void
    let widen: () -> Void
    let allLists: () -> Void
    let open: (SavedItem) -> Void

    var body: some View {
        if !listing.query.isEmpty {
            Card {
                EmptyState(
                    symbol: "magnifyingglass",
                    title: "Nothing of yours matches",
                    message: "Search looks through names, notes, tags and lists, everywhere.",
                    actionTitle: "Clear search",
                    action: clearQuery
                )
            }
        } else if listing.outsideScope > 0, let wider = scope.wider {
            NothingNearCard(
                scope: scope, outside: listing.outsideScope, nearest: listing.nearestOutside,
                listName: list, widenTitle: "Show \(wider.title.lowercasedFirst)",
                widen: widen, open: open
            )
        } else {
            Card {
                EmptyState(
                    symbol: "line.3.horizontal.decrease",
                    title: "Nothing in this list here",
                    message: "Choose another list, or show all lists.",
                    actionTitle: "All lists",
                    action: allLists
                )
            }
        }
    }
}

/// "Nothing saved within 50 km": how many are further, the nearest of them as a row to open
/// or go to, and one tap to widen.
private struct NothingNearCard: View {
    let scope: SavedScope
    let outside: Int
    let nearest: SavedItemHit?
    let listName: String?
    let widenTitle: String
    let widen: () -> Void
    let open: (SavedItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .lettering(.heading)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(outside.formatted()) further away\(listName.map { " in \($0)" } ?? "").")
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
            }
            if let nearest {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("The nearest")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, Space.xxs)
                    SavedListRow(
                        item: nearest.item, meters: nearest.distanceMeters, segment: .only, hiding: listName,
                        onGo: Directions.isAvailable(for: nearest.item) ? { Directions.open(nearest.item) } : nil,
                        action: { open(nearest.item) }
                    )
                }
            }
            InkButton(widenTitle, systemImage: "scope", action: widen)
        }
    }

    private var title: String {
        switch scope {
        case .nearby: "Nothing of yours within 50 km"
        case .newZealand: "Nothing of yours in New Zealand"
        case .everywhere: "Nothing of yours"
        }
    }
}

/// No origin yet: the list falls back to A to Z, and says how to get distances.
struct SavedLocationPrompt: View {
    var body: some View {
        Label {
            Text("No location yet, so these are A to Z. Turn on location, or search for a town to plan around.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "location.slash")
        }
        .font(.subheadline)
        .foregroundStyle(Color.textSecondary)
        .padding(.horizontal, Space.xxs)
        .padding(.vertical, Space.sm)
    }
}

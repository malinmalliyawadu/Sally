import SallyCore
import SwiftUI

/// What a typed search found: places, his own pins and towns, each in its own card. Towns
/// lead when the query starts a town's name ("taup"), otherwise they come last.
struct SearchResultsList: View {
    let query: String
    let results: SearchResults
    let zoom: Namespace.ID
    let open: (SearchRoute) -> Void
    let planAround: (Town) -> Void

    var body: some View {
        let now = AppClock.now
        VStack(alignment: .leading, spacing: Space.lg) {
            if results.isEmpty {
                EmptyState(
                    symbol: "magnifyingglass",
                    title: "Nothing called \u{201C}\(query)\u{201D}",
                    message: "Try part of a name, like \u{201C}pak\u{201D} or \u{201C}taupo\u{201D}. Search covers every place in Sally, your own pins and towns, with or without signal."
                )
            } else {
                if results.townsLead { towns }
                if !results.places.isEmpty {
                    group("Places", count: results.places.count) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(results.places.enumerated()), id: \.element.id) { index, hit in
                                if index > 0 { CardDivider() }
                                PlaceRow(hit: hit, now: now) { open(.place(hit.place)) }
                                    .matchedTransitionSource(id: hit.place.id, in: zoom)
                            }
                        }
                    }
                }
                if !results.pins.isEmpty || !results.unplacedPins.isEmpty {
                    group("Your pins", count: results.pins.count + results.unplacedPins.count) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(results.pins.enumerated()), id: \.element.id) { index, hit in
                                if index > 0 { CardDivider() }
                                pinRow(hit.item, meters: hit.distanceMeters)
                            }
                            ForEach(Array(results.unplacedPins.enumerated()), id: \.element.id) { index, item in
                                if index > 0 || !results.pins.isEmpty { CardDivider() }
                                pinRow(item, meters: nil)
                            }
                        }
                    }
                }
                if !results.townsLead { towns }
            }
        }
    }

    private func pinRow(_ item: SavedItem, meters: Double?) -> some View {
        SavedItemRow(
            item: item, meters: meters,
            onGo: Directions.isAvailable(for: item) ? { Directions.open(item) } : nil,
            action: { open(item.route) }
        )
        .matchedTransitionSource(id: item.zoomSource, in: zoom)
    }

    @ViewBuilder
    private var towns: some View {
        if !results.towns.isEmpty {
            group("Towns", count: nil) {
                ForEach(Array(results.towns.enumerated()), id: \.element.id) { index, town in
                    if index > 0 { CardDivider() }
                    TownRow(town: town) { planAround(town) }
                }
            }
        }
    }

    private func group<Content: View>(_ title: String, count: Int?, @ViewBuilder content: () -> Content) -> some View {
        let rows = content()
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title, count: count)
            Card { rows }
        }
    }
}

/// A town result: the action is planning around it.
private struct TownRow: View {
    let town: Town
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                ServiceTile(symbol: "building.2.fill", size: .sm)
                    .frame(width: PlaceTile.rowSide)
                VStack(alignment: .leading, spacing: 2) {
                    Text(town.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                    if let region = town.region, region != town.name {
                        Text(region)
                            .font(.subheadline)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Plan around")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minHeight: HitTarget.minimum)
            .contentShape(.rect)
        }
        .buttonStyle(PlaceRowStyle())
        .accessibilityLabel("Plan around \(town.name)")
    }
}

extension SavedItem {
    /// Where opening this goes: the place's detail, or the pin's.
    var route: SearchRoute {
        switch source {
        case .place(let place): .place(place)
        case .pin(let key): .pin(key)
        }
    }

    /// The id its row is a zoom source under, matching the detail's `navigationTransition`.
    var zoomSource: String {
        switch source {
        case .place(let place): place.id
        case .pin(let key): SearchRoute.pinSource(key)
        }
    }
}

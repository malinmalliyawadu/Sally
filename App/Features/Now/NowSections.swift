import SallyCore
import SwiftUI

/// Below the board: the next few options per essential, then the nearest top-ups.
struct NowSections: View {
    let now: Date
    let open: (Place) -> Void
    let showCategory: (PlaceCategory) -> Void
    let showSaved: () -> Void
    let zoom: Namespace.ID

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(UserStore.self) private var store
    /// One of Malin's own pins being shown (pins are not dataset places, so not a NowRoute).
    @State private var pinKey: String?

    var body: some View {
        let saved = model.savedNearest(in: store, within: Self.savedRadius, limit: 5)
        if !saved.isEmpty {
            section(title: "Saved", subtitle: "Nearest first, within 100 km", actionTitle: "See all", action: showSaved) {
                ForEach(Array(saved.enumerated()), id: \.element.id) { index, hit in
                    if index > 0 { CardDivider() }
                    SavedItemRow(
                        hit: hit,
                        onGo: { Directions.open(hit.item) },
                        action: {
                            switch hit.item.source {
                            case .place(let place): open(place)
                            case .pin(let key): pinKey = key
                            }
                        }
                    )
                    .modifier(SavedZoomSource(id: hit.item.place?.id, zoom: zoom))
                }
            }
            .navigationDestination(item: $pinKey) { key in
                PinDetailView(key: key)
            }
        }
        let topUps = TopUp.allCases.compactMap { topUp in model.nearest(topUp).map { (topUp, $0) } }
        if !topUps.isEmpty {
            section(title: "Top-ups", subtitle: "Toilets, water, dump stations and showers") {
                ForEach(Array(topUps.enumerated()), id: \.element.0) { index, pair in
                    if index > 0 { CardDivider() }
                    row(pair.1)
                }
            }
        }
        ForEach(Essential.allCases) { essential in
            let more = Array(model.answers(for: essential).dropFirst().prefix(3))
            if !more.isEmpty {
                section(title: essential.moreTitle, actionTitle: "See all", action: { showCategory(PlaceCategory(essential)) }) {
                    ForEach(Array(more.enumerated()), id: \.element.id) { index, hit in
                        if index > 0 { CardDivider() }
                        row(hit)
                    }
                }
            }
        }
    }

    /// Saved things further than this stay off the dashboard; See all shows everything.
    static let savedRadius: Double = 100_000

    private func row(_ hit: PlaceHit) -> some View {
        PlaceRow(hit: hit, now: now, detail: eta.driveTime(to: hit, from: model.origin).label) {
            open(hit.place)
        }
        .matchedTransitionSource(id: hit.place.id, in: zoom)
    }

    private func section<Content: View>(
        title: String, subtitle: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let rows = content()
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title, subtitle: subtitle, actionTitle: actionTitle, action: action)
            Card { rows }
        }
        .padding(.top, Space.xl)
    }
}

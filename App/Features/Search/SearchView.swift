import SallyCore
import SwiftUI

/// The Search tab. With an empty field it is the browse screen: the eight things Sally can
/// find as large blue service-sign tiles, each with the distance to the nearest one. Typing
/// searches by name across dataset places, saved pins and towns, offline.
struct SearchView: View {
    /// The search field's text. The field itself is the TabView's `.searchable`.
    @Binding var query: String
    /// True when this screen shows the search field itself (iOS 27 and later); false when the
    /// TabView's search tab provides it (iOS 26).
    var ownsSearchField: Bool

    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(PlaceSearch.self) private var search
    @State private var path: [SearchRoute] = []
    @State private var results: SearchResults?
    @State private var appliedLaunch = false
    @Namespace private var zoom

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    if trimmedQuery.isEmpty {
                        BrowseGrid { path.append(.category($0)) }
                    } else if let results {
                        SearchResultsList(
                            query: trimmedQuery, results: results, zoom: zoom,
                            open: { path.append(.place($0)) },
                            planAround: { town in
                                Haptics.commit()
                                model.planAround(town)
                                query = ""
                                model.show(.now)
                            }
                        )
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.xl)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .scrollEdgeBacking()
            .background(Color.surface)
            .modifier(OwnSearchField(isOn: ownsSearchField, text: $query))
            .navigationTitle("Search")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(for: SearchRoute.self) { route in
                switch route {
                case .category(let category):
                    CategoryListView(category: category, zoom: zoom) { path.append(.place($0)) }
                case .place(let place):
                    PlaceDestination(place: place)
                        .navigationTransition(.zoom(sourceID: place.id, in: zoom))
                }
            }
            .task(id: model.dataState) {
                await search.prepare(catalog: model.catalog, gazetteer: model.gazetteer)
                applyLaunchOptions()
            }
            .task(id: SearchKey(query: trimmedQuery, ready: search.index != nil, revision: store.revision)) {
                await runQuery()
            }
        }
    }

    /// Debounced lightly; a newer keystroke cancels this task before or during the match.
    private func runQuery() async {
        let text = trimmedQuery
        guard !text.isEmpty else {
            results = nil
            return
        }
        guard let index = search.index else { return }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let pins = store.pins().map(SavedItem.init(pin:))
        let found = await index.search(text, from: model.origin, pins: pins)
        guard !Task.isCancelled else { return }
        results = found
    }

    private func applyLaunchOptions() {
        guard !appliedLaunch, model.dataState == .ready else { return }
        appliedLaunch = true
        let options = LaunchOptions.current
        if let category = options.category { path = [.category(category)] }
    }

    private struct SearchKey: Equatable {
        let query: String
        let ready: Bool
        let revision: Int
    }
}

extension SearchView {
    static let prompt = "Places, saved pins and towns"
}

private struct OwnSearchField: ViewModifier {
    let isOn: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if isOn {
            content.searchable(text: $text, placement: .automatic, prompt: SearchView.prompt)
        } else {
            content
        }
    }
}

/// Where the Search tab's stack can go.
enum SearchRoute: Hashable {
    case category(PlaceCategory)
    case place(Place)
}

// MARK: - Browse

/// The browse grid: like a motorway services sign, the one place blue service tiles are
/// large. Each tile carries the distance to the nearest one, so the screen answers before
/// any tap.
private struct BrowseGrid: View {
    let open: (PlaceCategory) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Space.sm),
            count: dynamicTypeSize >= .accessibility1 ? 1 : 2
        )
        LazyVGrid(columns: columns, spacing: Space.sm) {
            ForEach(PlaceCategory.allCases) { category in
                ServiceSignTile(category: category, nearest: model.hits(for: category).first) {
                    open(category)
                }
            }
        }
    }
}

/// One large service-sign tile: flat blue sheeting, white keyline, white pictogram and name,
/// and the nearest distance in sign numerals.
private struct ServiceSignTile: View {
    let category: PlaceCategory
    let nearest: PlaceHit?
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Image(systemName: category.pictogram)
                    .font(.system(size: 30, weight: .semibold))
                    .frame(height: 36, alignment: .leading)
                    .accessibilityHidden(true)
                Spacer(minLength: Space.xs)
                Text(category.title)
                    .signFont(.legend)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                Group {
                    if let nearest {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("Nearest")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.signBlueLegendSecondary)
                            Text(Format.distance(nearest.distanceMeters))
                                .font(.footnote.weight(.bold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    } else {
                        Text(Essential.nothingNearby)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.signBlueLegendSecondary)
                    }
                }
                .lineLimit(1)
            }
            .foregroundStyle(Color.signWhite)
            .padding(Space.md)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(Color.signBlue, in: shape)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.concentric(Radius.card, inset: Radius.keylineInset), style: .continuous)
                    .strokeBorder(Color.signWhite, lineWidth: Radius.keylineWidth)
                    .padding(Radius.keylineInset)
            }
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        guard let nearest else { return "\(category.title), nothing nearby" }
        return "\(category.title), nearest \(Format.distanceSpoken(nearest.distanceMeters))"
    }
}

// MARK: - Results

private struct SearchResultsList: View {
    let query: String
    let results: SearchResults
    let zoom: Namespace.ID
    let open: (Place) -> Void
    let planAround: (Town) -> Void

    var body: some View {
        let now = AppClock.now
        if results.isEmpty {
            Card {
                EmptyState(
                    symbol: "magnifyingglass",
                    title: "Nothing called \u{201C}\(query)\u{201D}",
                    message: "Try part of a name, like \u{201C}pak\u{201D} or \u{201C}taupo\u{201D}. Search covers every place in Sally, your saved pins and towns, with or without signal."
                )
            }
        } else {
            if results.townsLead { towns }
            if !results.places.isEmpty {
                group("Places") {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(results.places.enumerated()), id: \.element.id) { index, hit in
                            if index > 0 { CardDivider() }
                            PlaceRow(hit: hit, now: now) { open(hit.place) }
                                .matchedTransitionSource(id: hit.place.id, in: zoom)
                        }
                    }
                }
            }
            if !results.pins.isEmpty || !results.unplacedPins.isEmpty {
                group("Saved pins") {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(results.pins.enumerated()), id: \.element.id) { index, hit in
                            if index > 0 { CardDivider() }
                            SavedItemRow(hit: hit, onGo: { Directions.open(hit.item) })
                        }
                        ForEach(Array(results.unplacedPins.enumerated()), id: \.element.id) { index, item in
                            if index > 0 || !results.pins.isEmpty { CardDivider() }
                            SavedItemRow(item: item)
                        }
                    }
                }
            }
            if !results.townsLead { towns }
        }
    }

    @ViewBuilder
    private var towns: some View {
        if !results.towns.isEmpty {
            group("Towns") {
                ForEach(Array(results.towns.enumerated()), id: \.element.id) { index, town in
                    if index > 0 { CardDivider() }
                    TownRow(town: town) { planAround(town) }
                }
            }
        }
    }


    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        let rows = content()
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title)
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(town.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.ink)
                    if let region = town.region, region != town.name {
                        Text(region)
                            .font(.subheadline)
                            .foregroundStyle(Color.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Plan around")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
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

import SallyCore
import SwiftUI

/// Search, the detached button at the end of the tab bar: the home for looking things up.
///
/// With an empty field it is the browse page (`SearchBrowse`), set like the index of a travel
/// guide: the eight needs, his own places, and places to see by kind.
/// Typing searches by name across dataset places, his pins and towns, offline.
///
/// Every list in the app that is not on art lives in this stack: a need's ranked list, a kind
/// of thing to see, Your places and the Google Maps import. Other screens reach them with
/// `AppModel.show(.search, route:)`.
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
    @State private var appliedRequest: UUID?
    @Namespace private var zoom

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                Group {
                    if trimmedQuery.isEmpty {
                        SearchBrowse(zoom: zoom) { path.append($0) }
                    } else if let results {
                        SearchResultsList(
                            query: trimmedQuery, results: results, zoom: zoom,
                            open: { path.append($0) },
                            planAround: { town in
                                Haptics.commit()
                                model.planAround(town)
                                query = ""
                                model.show(.today)
                            }
                        )
                        .padding(.horizontal, Space.screen)
                    }
                }
                .padding(.top, Space.xs)
                .padding(.bottom, Space.xl)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .scrollEdgeBacking()
            .background(Color.ground)
            .modifier(OwnSearchField(isOn: ownsSearchField, text: $query))
            .background { SearchPlaceholderInk().frame(width: 0, height: 0).accessibilityHidden(true) }
            .barTitle("Search", large: true)
            .navigationDestination(for: SearchRoute.self) { destination($0) }
            .task(id: model.dataState) {
                await search.prepare(catalog: model.catalog, gazetteer: model.gazetteer)
                applyLaunchOptions()
            }
            .task(id: SearchKey(query: trimmedQuery, ready: search.index != nil, revision: store.revision)) {
                await runQuery()
            }
            .onChange(of: model.tabRequest, initial: true) { _, request in
                apply(request)
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: SearchRoute) -> some View {
        let open: (SearchRoute) -> Void = { path.append($0) }
        switch route {
        case .category(let category):
            CategoryListView(category: category, zoom: zoom) { path.append(.place($0)) }
        case .discover(let kind):
            DiscoverListView(kind: kind, initialReach: DiscoverLaunch.reach ?? .hour, zoom: zoom) { path.append(.place($0)) }
        case .place(let place):
            PlaceDestination(place: place)
                .navigationTransition(.zoom(sourceID: place.id, in: zoom))
        case .pin(let key):
            PinDetailView(key: key)
                .navigationTransition(.zoom(sourceID: SearchRoute.pinSource(key), in: zoom))
        case .saved:
            SavedView(zoom: zoom, open: open)
        case .importGoogleMaps:
            GoogleMapsImportView()
        case .imported:
            ImportedPlacesView()
        case .toCheck:
            PlacesToCheckView()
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
        let found = await index.search(text, from: model.origin, pins: store.pinItems())
        guard !Task.isCancelled else { return }
        results = found
    }

    /// A screen asked for from elsewhere: "See them" after an import lands on Your places.
    /// The Search tab is built on first show, so the request may predate this view.
    private func apply(_ request: TabRequest?) {
        guard let request, request.tab == .search, request.id != appliedRequest else { return }
        appliedRequest = request.id
        guard let route = request.route else { return }
        query = ""
        path = [route]
    }

    private func applyLaunchOptions() {
        guard !appliedLaunch, model.dataState == .ready else { return }
        appliedLaunch = true
        if let category = LaunchOptions.current.category { path = [.category(category)] }
    }

    private struct SearchKey: Equatable {
        let query: String
        let ready: Bool
        let revision: Int
    }
}

extension SearchView {
    static let prompt = "Places, your pins and towns"
}

/// Inks the system search field's placeholder so it reads at 4.5:1 or better.
///
/// The system's placeholder grey is about 2.3:1 on the field by day and 3.5:1 by night. SwiftUI drops any colour given to the
/// `.searchable` prompt `Text`, and UIKit's appearance proxies do not reach the placeholder,
/// so this zero-size view finds the field in its window and gives it an attributed
/// placeholder with the same words. The field stays the system's own; only the placeholder's
/// colour changes. It looks again whenever the Search screen lays out, so a field the system
/// rebuilds (the iOS 26 tab bar's, on returning to the tab) is inked too.
private struct SearchPlaceholderInk: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ probe: Probe, context: Context) { probe.inkSoon() }

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            inkSoon()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            inkSoon()
        }

        /// After the current pass, so the field SwiftUI is adding this frame exists.
        func inkSoon() {
            DispatchQueue.main.async { [weak self] in self?.ink() }
        }

        private func ink() {
            guard let window else { return }
            for field in Self.searchFields(in: window) where field.placeholder == SearchView.prompt {
                let current = field.attributedPlaceholder?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
                guard current !== Self.ink else { continue }
                field.attributedPlaceholder = NSAttributedString(string: SearchView.prompt, attributes: [.foregroundColor: Self.ink])
            }
        }

        /// The field draws its placeholder at about 77% over its own fill, so by day
        /// `textSecondary` would land at 3.1:1; `textPrimary` lands at about 5:1, and reads as
        /// secondary after that blend. By night `textSecondary` lands at 5:1.
        private static let ink = UIColor { traits in
            UIColor(traits.userInterfaceStyle == .dark ? Color.textSecondary : Color.textPrimary).resolvedColor(with: traits)
        }

        private static func searchFields(in view: UIView) -> [UISearchTextField] {
            if let field = view as? UISearchTextField { return [field] }
            return view.subviews.flatMap(searchFields(in:))
        }
    }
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

/// Where the Search stack can go.
enum SearchRoute: Hashable {
    /// A need or top-up's ranked list.
    case category(PlaceCategory)
    /// Every walk, waterfall or other thing to see of one kind near here.
    case discover(PlaceKind)
    case place(Place)
    /// One of his own pins, by key.
    case pin(String)
    /// Your places: everything he saved and imported, nearest first.
    case saved
    case importGoogleMaps
    /// What came in from Google Maps, list by list.
    case imported
    /// Pins the refiner could not pinpoint.
    case toCheck

    /// The zoom source id for a pin's row, apart from dataset place ids.
    static func pinSource(_ key: String) -> String { "pin:\(key)" }
}

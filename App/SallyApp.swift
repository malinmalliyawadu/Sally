import SallyCore
import SwiftData
import SwiftUI

@main
struct SallyApp: App {
    @State private var model = AppModel.shared
    @State private var preferences = Preferences.shared
    @State private var store = UserStore.shared

    init() {
        NavigationBarStyle.install()
        #if DEBUG
        assert(SignFontCache.isAvailable, "Overpass is not registered; sign type would fall back to SF")
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(preferences)
                .environment(model.eta)
                .environment(model.weather)
                .environment(store)
                .environment(Connectivity.shared)
                .environment(PlaceSearch.shared)
                .modelContainer(store.container)
                .preferredColorScheme(preferences.effectiveColorScheme)
                .tint(Color.ink)
                .task { await model.start() }
        }
    }
}

/// The tab bar, in order: Now, Discover, Saved, and Search as the detached search button.
/// Titles and symbols live here only; CarPlay's tabs (`CarPlayTab`) reuse them.
enum AppTab: String, CaseIterable, Hashable {
    case now
    case discover
    case saved
    case search

    var title: String {
        switch self {
        case .now: "Now"
        case .discover: "Discover"
        case .saved: "Saved"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .now: "signpost.right.fill"
        case .discover: "binoculars.fill"
        case .saved: "bookmark.fill"
        case .search: "magnifyingglass"
        }
    }

    /// The tab to open at launch: `-sallyTab`, unless a launch argument needs another one.
    static var launchTab: AppTab {
        let options = LaunchOptions.current
        if options.category != nil || options.query != nil { return .search }
        if options.placeID != nil || options.screen != nil { return .now }
        if let tab = options.initialTab.flatMap(AppTab.init(rawValue:)) { return tab }
        return .now
    }
}

struct RootView: View {
    @State private var tab: AppTab = .launchTab
    /// Search's query, shared by both placements of the search field (see the Search tab).
    @State private var searchQuery = LaunchOptions.current.query ?? ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView(selection: $tab) {
            Tab(AppTab.now.title, systemImage: AppTab.now.symbol, value: AppTab.now) {
                NowView()
            }
            Tab(AppTab.discover.title, systemImage: AppTab.discover.symbol, value: AppTab.discover) {
                DiscoverView(showTab: { tab = $0 })
            }
            Tab(AppTab.saved.title, systemImage: AppTab.saved.symbol, value: AppTab.saved) {
                SavedView()
            }
            // Search is the detached circular button at the trailing end of the bar. On iOS 27
            // that is the `.prominent` role (the `.search` role sits inside the pill there),
            // and the search field belongs to the Search screen. On iOS 26 the `.search` role
            // is the detached button and the field is the TabView's.
            if #available(iOS 27.0, *) {
                Tab(AppTab.search.title, systemImage: AppTab.search.symbol, value: AppTab.search, role: .prominent) {
                    SearchView(query: $searchQuery, ownsSearchField: true)
                }
            } else {
                Tab(value: AppTab.search, role: .search) {
                    SearchView(query: $searchQuery, ownsSearchField: false)
                }
            }
        }
        .modifier(TabSearchField(text: $searchQuery))
        .debugLaunchScreens()
        .onChange(of: model.tabRequest) { _, request in
            if let request { tab = request.tab }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.location.start() }
        }
    }
}

/// iOS 26: the search field is the TabView's, so the system expands it in place of the bar
/// when the Search tab is selected. iOS 27 and later: the Search screen owns its field.
private struct TabSearchField: ViewModifier {
    @Binding var text: String

    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content
        } else {
            content.searchable(text: $text, prompt: SearchView.prompt)
        }
    }
}

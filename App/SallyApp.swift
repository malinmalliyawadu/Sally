import SallyCore
import SwiftData
import SwiftUI

@main
struct SallyApp: App {
    /// Lets the system hand Sally an overnight stop while she is in the background.
    @UIApplicationDelegateAdaptor(SallyAppDelegate.self) private var appDelegate
    @State private var model = AppModel.shared
    @State private var preferences = Preferences.shared
    @State private var store = UserStore.shared
    @State private var power = VanPower.shared

    init() {
        #if DEBUG
        assert(LetteringCache.isAvailable, "Gabarito is not registered; lettering would fall back to SF")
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
                .environment(power)
                .environment(Connectivity.shared)
                .environment(PlaceSearch.shared)
                .modelContainer(store.container)
                .preferredColorScheme(preferences.effectiveColorScheme)
                .tint(Color.textPrimary)
                .landLab() // DEBUG: -sallyLandLab opens the land lab (App/Land/LandLab.swift)
        }
    }
}

/// The tab bar, in order: Today, Map, Trip, and Search as the detached search button.
/// Titles and symbols live here only; CarPlay's tabs (`CarPlayTab`) reuse them.
enum AppTab: String, CaseIterable, Hashable {
    case today
    case map
    case trip
    case search

    var title: String {
        switch self {
        case .today: "Today"
        case .map: "Map"
        case .trip: "Trip"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.horizon.fill"
        case .map: "mountain.2.fill"
        case .trip: "point.bottomleft.forward.to.point.topright.scurvepath.fill"
        case .search: "magnifyingglass"
        }
    }

    /// The tab to open at launch: `-sallyTab`, unless a launch argument needs another one.
    static var launchTab: AppTab {
        let options = LaunchOptions.current
        if options.category != nil || options.query != nil { return .search }
        if options.placeID != nil || options.screen != nil { return .today }
        if let tab = options.initialTab.flatMap(AppTab.init(rawValue:)) { return tab }
        return .today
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
            Tab(AppTab.today.title, systemImage: AppTab.today.symbol, value: AppTab.today) {
                TodayView()
            }
            Tab(AppTab.map.title, systemImage: AppTab.map.symbol, value: AppTab.map) {
                MapScreen()
            }
            Tab(AppTab.trip.title, systemImage: AppTab.trip.symbol, value: AppTab.trip) {
                TripView()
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Not before the scene is on screen: a background wake for the trip log may
            // connect it, and must not load the dataset or start following the location.
            guard phase != .background else {
                VanPower.shared.deactivate(.phone)
                return
            }
            Task { await model.start() }
            if phase == .active {
                model.location.start()
                // Hears the solar controller and asks after the River while Sally is open.
                VanPower.shared.activate(.phone)
            }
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

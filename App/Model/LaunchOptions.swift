import Foundation
import SallyCore

/// Debug launch arguments, read once at launch. DEBUG builds only; release builds always get
/// the defaults. Never surfaced in the UI.
///
/// - `-sallyLocation <lat>,<lon>`: pin the origin, skipping CoreLocation.
/// - `-sallyTab <now|discover|saved|search>`: open a tab (one not built yet opens Now).
/// - `-sallyNow <ISO8601>`: pin the clock (it then runs forward from that moment).
/// - `-sallyAppearance <light|dark>`: force a colour scheme.
/// - `-sallyPlace <place id>`: open that place's detail screen (on the Now tab).
/// - `-sallyScreen <settings|towns>`: open Settings or the town picker over Now.
/// - `-sallyCategory <shower|sleep|food|diesel|toilet|showers|water|dump>`: open that
///   category's list in Search.
/// - `-sallyQuery <text>`: open Search with the text typed.
/// - `-sallySheet <logPrice|fillUp>`: with `-sallyPlace`, open that sheet on the detail.
/// - `-sallyScrollTo <hours|facilities|camp|fuel|contact|footer>`: scroll the detail screen
///   to that section.
/// - `-sallyDieselLog`: with `-sallyCategory diesel`, open the diesel log.
/// - `-sallyFilter <all|free|doc|holidayParks|nzmca|discount|openNow>` and
///   `-sallyOrder <sally|nearest>`: with `-sallyCategory`, start the list filtered or ordered.
/// - `-sallyPin <key>`: open the detail for one of Malin's own pins.
/// - `-sallySeedDiesel`: add sample fill-ups and logged prices around Taupō (DEBUG only,
///   idempotent).
/// - `-sallySeedPins`: add two invented own pins, keys `debug:exact` and `debug:approx`.
/// - `-sallyScreen import`: open the Google Maps import (on the Saved tab).
/// - `-sallyImport <path>[:<path>...]`: run the import of those host paths at launch,
///   through the same code path as the Files picker, and land on the review step.
/// - `-sallyImportAuto`: with `-sallyImport`, accept the review and import.
/// - `-sallyClearPins`: delete every own pin at launch, before anything else.
/// - `-sallyRefine <n>`: let the background refiner make at most n MapKit lookups this
///   launch. In the simulator it makes none without this flag.
/// - `-sallyArrival`: replay the Saved tab's arrival moment, as after an import.
/// - `-sallyDiscoverPlace <place id>`: open that place on the Discover tab (its Discover
///   detail for walks, sights and the other things worth seeing).
/// - `-sallyDiscoverKind <walk|viewpoint|waterfall|hotPool|beach|swimming|sight>`: open that
///   kind's "See all" list on the Discover tab.
/// - `-sallyReach <around|hour|further>`: start Discover at that reach.
/// - `-sallyWalkLength <any|underHour|fewHours|dayWalk|overnight>` and
///   `-sallyWalkGrade <any|easy|intermediate|hard>`: with `-sallyDiscoverKind walk`, start the
///   walk list filtered.
/// - `-sallySeedDiscoverPins`: add invented own pins near the Discover test places (Taupō,
///   Queenstown, Wellington, Milford Sound, Punakaiki), keys `debug:discover-*`. Idempotent.
/// - `-sallyMeasureLaunch`: print launch-to-ready time and memory footprint once the data
///   is loaded (`SALLY_METRICS` on stdout).
nonisolated struct LaunchOptions: Sendable {
    var pinnedLocation: Coordinate?
    var initialTab: String?
    var pinnedNow: Date?
    var appearance: String?
    var placeID: String?
    var screen: Screen?
    var category: PlaceCategory?
    var query: String?
    var sheet: String?
    var scrollTo: String?
    var dieselLog = false
    var pinKey: String?
    var listFilter: String?
    var listOrder: String?
    var seedDiesel = false
    var seedPins = false
    var openImport = false
    var importPaths: [String] = []
    var importAuto = false
    var clearPins = false
    var refineLimit: Int?
    var replayArrival = false
    var measureLaunch = false
    var discoverPlaceID: String?
    var discoverKind: String?
    var discoverReach: String?
    var walkLength: String?
    var walkGrade: String?
    var seedDiscoverPins = false

    /// Screens `-sallyScreen` can open.
    enum Screen: String, Sendable {
        case settings
        case towns
    }

    static let current: LaunchOptions = {
        #if DEBUG
        // Read the raw arguments rather than UserDefaults: a southern latitude starts with
        // "-", which the argument domain would mistake for another flag.
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: "-\(flag)"), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        var options = LaunchOptions()
        if let raw = value("sallyLocation") {
            let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 { options.pinnedLocation = Coordinate(lat: parts[0], lon: parts[1]) }
        }
        options.initialTab = value("sallyTab")?.lowercased()
        if let raw = value("sallyNow") {
            let full = ISO8601DateFormatter()
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            options.pinnedNow = full.date(from: raw) ?? fractional.date(from: raw)
        }
        options.appearance = value("sallyAppearance")?.lowercased()
        options.placeID = value("sallyPlace")
        options.screen = value("sallyScreen").flatMap { Screen(rawValue: $0.lowercased()) }
        options.category = value("sallyCategory").flatMap { PlaceCategory(rawValue: $0.lowercased()) }
        options.query = value("sallyQuery")
        options.sheet = value("sallySheet")
        options.scrollTo = value("sallyScrollTo")
        options.dieselLog = arguments.contains("-sallyDieselLog")
        options.pinKey = value("sallyPin")
        options.listFilter = value("sallyFilter")
        options.listOrder = value("sallyOrder")
        options.seedDiesel = arguments.contains("-sallySeedDiesel")
        options.seedPins = arguments.contains("-sallySeedPins")
        options.importPaths = value("sallyImport")?.split(separator: ":").map(String.init) ?? []
        options.importAuto = arguments.contains("-sallyImportAuto")
        options.openImport = value("sallyScreen")?.lowercased() == "import" || !options.importPaths.isEmpty
        // The import opens over the Saved tab.
        if options.openImport, options.initialTab == nil { options.initialTab = "saved" }
        options.clearPins = arguments.contains("-sallyClearPins")
        options.refineLimit = value("sallyRefine").flatMap { Int($0) }
        options.replayArrival = arguments.contains("-sallyArrival")
        options.measureLaunch = arguments.contains("-sallyMeasureLaunch")
        options.discoverPlaceID = value("sallyDiscoverPlace")
        options.discoverKind = value("sallyDiscoverKind")
        options.discoverReach = value("sallyReach")
        options.walkLength = value("sallyWalkLength")
        options.walkGrade = value("sallyWalkGrade")
        options.seedDiscoverPins = arguments.contains("-sallySeedDiscoverPins")
        // Discover's own screens open over the Discover tab.
        if options.discoverPlaceID != nil || options.discoverKind != nil, options.initialTab == nil {
            options.initialTab = "discover"
        }
        return options
        #else
        return LaunchOptions()
        #endif
    }()
}

/// The app's single clock. Everything time-dependent (open now, sun times, countdowns) asks
/// `AppClock.now` so `-sallyNow` drives the whole app consistently.
nonisolated enum AppClock {
    private static let launch = Date()

    static var now: Date {
        guard let pinned = LaunchOptions.current.pinnedNow else { return Date() }
        return pinned.addingTimeInterval(Date().timeIntervalSince(launch))
    }
}

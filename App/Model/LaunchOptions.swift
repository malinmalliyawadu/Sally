import CoreGraphics
import Foundation
import SallyCore

/// Debug launch arguments, read once at launch. DEBUG builds only; release builds always get
/// the defaults. Never surfaced in the UI.
///
/// - `-sallyLocation <lat>,<lon>`: pin the origin, skipping CoreLocation.
/// - `-sallyTab <today|map|trip|search>`: open a tab.
/// - `-sallyNow <ISO8601>`: pin the clock (it then runs forward from that moment).
/// - `-sallyAppearance <light|dark>`: force a colour scheme.
/// - `-sallyPlace <place id>`: open that place's detail screen (on the Today tab).
/// - `-sallyScreen <settings|towns|saved>`: open Settings or the town picker over Today, or
///   Your places in Search.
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
/// - `-sallyScreen import`: open the Google Maps import (over the Today tab).
/// - `-sallyImport <path>[:<path>...]`: run the import of those host paths at launch,
///   through the same code path as the Files picker, and land on the review step.
/// - `-sallyImportAuto`: with `-sallyImport`, accept the review and import.
/// - `-sallyClearPins`: delete every own pin at launch, before anything else.
/// - `-sallyRefine <n>`: let the background refiner make at most n MapKit lookups this
///   launch. In the simulator it makes none without this flag.
/// - `-sallyArrival`: replay the arrival moment of Your places, as after an import.
/// - `-sallyDiscoverPlace <place id>`: open that place's detail (walks, sights and the other
///   things worth seeing).
/// - `-sallyDiscoverKind <walk|viewpoint|waterfall|hotPool|beach|swimming|sight>`: open that
///   kind's list in Search.
/// - `-sallyReach <around|hour|further>`: start that list at that reach.
/// - `-sallyWalkLength <any|underHour|fewHours|dayWalk|overnight>` and
///   `-sallyWalkGrade <any|easy|intermediate|hard>`: with `-sallyDiscoverKind walk`, start the
///   walk list filtered.
/// - `-sallySeedDiscoverPins`: add invented own pins near the Discover test places (Taupō,
///   Queenstown, Wellington, Milford Sound, Punakaiki), keys `debug:discover-*`. Idempotent.
/// - `-sallySeedTrip`: write an invented trip of 14 stays from Cape Reinga to Queenstown at
///   real camps, marked as seed data and shown instead of the real trip log until cleared.
///   Idempotent.
/// - `-sallyClearTrip`: remove the seeded trip at launch (real trip records are never touched).
/// - `-sallySeedTripStays <n>`: with `-sallySeedTrip`, seed a longer trip of n stays (the
///   same route driven lap after lap), for testing the wall at scale.
/// - `-sallyStay <index>`: with `-sallyTab trip`, open that stay of the trip (0 is the newest).
/// - `-sallyTripState <off|asking|needsAlways|needsAlwaysSettings|recording|needsPrecise|denied|restricted>`:
///   show the Trip screen as if the trip log were in that state, whatever the permission is.
/// - `-sallyIdea <n>`: open Today on idea n (0 is the first poster).
/// - `-sallyLightUp`: play the light coming up on Today again, even if it already has today.
/// - `-sallyTilt <x>,<y>`: hold the posters' tilt parallax at that eye (each -1...1, positive
///   right and down) instead of following the phone; the simulator has no motion.
/// - `-sallyLens <sleep|see|shower|food|diesel|yours|toilet|showers|water|dump>`: open the map
///   on that lens. `-sallySpan <km>` sets how wide the map looks, `-sallyPitch <deg>` tilts it,
///   and `-sallyMapSelect <index>` brings that card to the front. Any of them skips the map's
///   opening flight.
/// - `-sallyPosterStats`: print how long each poster takes to read, compose, paint and save
///   (`SALLY_POSTER` on stdout).
/// - `-sallyMapStats`: print the map's frame counts and costs each second it moves
///   (`SALLY_MAP` on stdout).
/// - `-sallyPower <sunny|river|plugin|none>`: show invented power readings (the sun charging
///   hard; the River low; evening with a low house battery before a dull day; nothing set up)
///   instead of listening to the van. Nothing is saved.
/// - `-sallyScreen power`: open the Power screen on Today; `-sallyScreen powerSetup` its setup.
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
    var seedTrip = false
    var clearTrip = false
    var mapLens: String?
    var mapSpan: Double?
    var mapPitch: Double?
    var mapSelect: Int?
    var mapStats = false
    var posterStats = false

    /// True when a launch argument sets up the map, so it skips its opening flight.
    var setsUpMap: Bool { mapLens != nil || mapSpan != nil || mapPitch != nil || mapSelect != nil }
    var ideaPage: Int?
    var replayLightUp = false
    var tilt: CGVector?
    var stayIndex: Int?
    var seedTripStays: Int?
    var tripState: String?
    var power: String?

    /// Screens `-sallyScreen` can open.
    enum Screen: String, Sendable {
        case settings
        case towns
        case saved
        case power
        case powerSetup = "powersetup"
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
        options.seedTrip = arguments.contains("-sallySeedTrip")
        options.clearTrip = arguments.contains("-sallyClearTrip")
        options.mapLens = value("sallyLens")?.lowercased()
        options.mapSpan = value("sallySpan").flatMap(Double.init)
        options.mapPitch = value("sallyPitch").flatMap(Double.init)
        options.mapSelect = value("sallyMapSelect").flatMap { Int($0) }
        options.mapStats = arguments.contains("-sallyMapStats")
        options.posterStats = arguments.contains("-sallyPosterStats")
        options.ideaPage = value("sallyIdea").flatMap { Int($0) }
        options.replayLightUp = arguments.contains("-sallyLightUp")
        if let raw = value("sallyTilt") {
            let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 2 { options.tilt = CGVector(dx: parts[0], dy: parts[1]) }
        }
        options.stayIndex = value("sallyStay").flatMap { Int($0) }
        options.seedTripStays = value("sallySeedTripStays").flatMap { Int($0) }
        options.tripState = value("sallyTripState")?.lowercased()
        options.power = value("sallyPower")?.lowercased()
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

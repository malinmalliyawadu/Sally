import Foundation
import SallyCore

/// One thing in Malin's Saved collection, whichever kind it is: a place from the bundled
/// dataset he saved from a detail screen, or one of his own pins (Google Maps imports and
/// shares). Screens and CarPlay show saved things through this type only.
///
/// A value snapshot: it copies what it needs out of SwiftData, so it is safe to hold, sort
/// and pass around.
nonisolated struct SavedItem: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        /// A dataset place, with its saved note.
        case place(Place)
        /// An own pin, by `SavedPin.key`.
        case pin(key: String)
    }

    /// "place:<Place.id>" or "pin:<SavedPin.key>".
    let id: String
    let source: Source
    let name: String
    /// Nil for a pin that is not geocoded yet.
    let coordinate: Coordinate?
    /// The quiet second line: the place's subtitle, or a pin's lists or address.
    let subtitle: String?
    /// SF Symbol for the row's service tile.
    let symbol: String
    let note: String?
    /// Every list an own pin came from; empty for dataset places.
    let listNames: [String]
    /// True when the position is approximate, so distances read "about 3 km".
    let isApproximate: Bool
    /// Google Maps tags on an own pin.
    var tags: [String] = []
    /// The Google Maps link an own pin came with: where an approximate pin's Go goes.
    var googleURL: String?
    var address: String?
    /// True for a pin from a Google Takeout import.
    var isImported = false
    /// The refiner's progress with an own pin (`.notNeeded` for dataset places).
    var refineState: PinRefineState = .notNeeded
    /// An own pin with no name of its own yet ("Dropped pin" until it is named).
    var isUnnamed = false
    /// Lowercased, accent-free text to match a search against: name, note, tags, lists,
    /// address. Built once per snapshot.
    var searchText = ""

    /// The dataset place, when this is one.
    var place: Place? {
        if case .place(let place) = source { place } else { nil }
    }

    init(place: Place, note: String?) {
        id = "place:\(place.id)"
        source = .place(place)
        name = place.name
        coordinate = Coordinate(lat: place.lat, lon: place.lon)
        subtitle = place.quietSubtitle()
        symbol = place.symbolName
        self.note = note
        listNames = []
        isApproximate = false
        searchText = Self.searchable([place.name, note, place.locality].compactMap { $0 })
    }

    @MainActor
    init(pin: SavedPin) {
        id = "pin:\(pin.key)"
        source = .pin(key: pin.key)
        name = pin.name.isEmpty ? "Dropped pin" : pin.name
        coordinate = pin.coordinate
        let lists = pin.listNames.joined(separator: ", ")
        subtitle = lists.isEmpty ? pin.address : lists
        symbol = Self.symbol(forLists: pin.listNames)
        note = pin.note
        listNames = pin.listNames
        isApproximate = pin.accuracy == .approximate
        tags = pin.tags
        googleURL = pin.googleURL
        address = pin.address
        isImported = pin.isImported
        refineState = pin.refineState
        isUnnamed = pin.name.isEmpty
        searchText = Self.searchable([pin.name, pin.note, pin.address].compactMap { $0 } + pin.tags + pin.listNames)
    }

    /// The pictogram for an own pin.
    static let pinSymbol = "mappin"

    /// An own pin's pictogram from the Google list it is in, as Google Maps draws them:
    /// a heart for favourites, a flag for want to go, a star for starred places.
    static func symbol(forLists lists: [String]) -> String {
        guard let list = primaryList(of: lists) else { return pinSymbol }
        let folded = list.lowercased()
        if folded.hasPrefix("favo") { return "heart.fill" }
        if folded == GoogleTakeout.starredListName.lowercased() { return "star.fill" }
        if folded == "want to go" { return "flag.fill" }
        if folded == GoogleTakeout.labelledListName.lowercased() { return "house.fill" }
        return pinSymbol
    }

    /// The list that names a pin on its row, the same one its pictogram comes from:
    /// favourites, then starred, then want to go, then labelled, then the first list.
    static func primaryList(of lists: [String]) -> String? {
        let ranks: [(String) -> Bool] = [
            { $0.hasPrefix("favo") },
            { $0 == GoogleTakeout.starredListName.lowercased() },
            { $0 == "want to go" },
            { $0 == GoogleTakeout.labelledListName.lowercased() },
        ]
        for matches in ranks {
            if let list = lists.first(where: { matches($0.lowercased()) }) { return list }
        }
        return lists.first
    }

    /// See `primaryList(of:)`.
    var primaryListName: String? { Self.primaryList(of: listNames) }

    /// Folds case and accents ("Taupō" matches "taupo").
    static func searchable(_ parts: [String]) -> String {
        parts.joined(separator: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

/// A saved thing with its straight-line distance from the origin.
nonisolated struct SavedItemHit: Identifiable, Hashable, Sendable {
    let item: SavedItem
    let distanceMeters: Double
    var id: String { item.id }
}

extension UserStore {
    /// Every own pin as a value snapshot, newest first. Cached per revision, so thousands of
    /// pins cost one pass per change, not one per view update.
    func pinItems() -> [SavedItem] {
        if let pinItemCache, pinItemCache.revision == revision { return pinItemCache.items }
        let items = pins().map(SavedItem.init(pin:))
        pinItemCache = (revision, items)
        return items
    }

    /// Imported pins per Google list, most places first.
    func importedListCounts() -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in pinItems() where item.isImported {
            for list in item.listNames { counts[list, default: 0] += 1 }
        }
        return counts.map { ($0.key, $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    /// How many pins came from Google Takeout.
    func importedPinCount() -> Int {
        pinItems().reduce(0) { $0 + ($1.isImported ? 1 : 0) }
    }
}

extension AppModel {
    /// Saved things nearest first from the current origin: dataset places Malin saved plus
    /// his own pins that have coordinates. Empty with no origin.
    ///
    /// - Parameters:
    ///   - within: drop anything further than this many metres. His Google lists are
    ///     worldwide, so a dashboard should always pass a cut-off.
    ///   - limit: at most this many.
    func savedNearest(in store: UserStore = .shared, within: Double? = nil, limit: Int? = nil) -> [SavedItemHit] {
        guard let origin else { return [] }
        var hits: [SavedItemHit] = []
        for saved in store.savedPlaces() {
            guard let place = place(id: saved.placeID) else { continue }
            let item = SavedItem(place: place, note: saved.note)
            hits.append(SavedItemHit(item: item, distanceMeters: Geo.distance(origin, item.coordinate!)))
        }
        for item in store.pinItems() {
            guard let coordinate = item.coordinate else { continue }
            let distance = Geo.distance(origin, coordinate)
            if let within, distance > within { continue }
            hits.append(SavedItemHit(item: item, distanceMeters: distance))
        }
        if let within { hits.removeAll { $0.distanceMeters > within } }
        hits.sort { $0.distanceMeters < $1.distanceMeters }
        if let limit, hits.count > limit { hits.removeSubrange(limit...) }
        return hits
    }

    /// Own pins with no coordinates yet (still to geocode, or failed), for the Saved screen.
    func unplacedPins(in store: UserStore = .shared) -> [SavedItem] {
        store.pinItems().filter { $0.coordinate == nil }
    }
}

/// How far the Saved screen looks. Malin's Google lists are worldwide, so the screen always
/// has a cut-off and a plain way to widen it.
nonisolated enum SavedScope: String, CaseIterable, Identifiable, Sendable {
    case nearby
    case newZealand
    case everywhere

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nearby: "Within 50 km"
        case .newZealand: "All of New Zealand"
        case .everywhere: "Everywhere"
        }
    }

    static let nearbyRadius: Double = 50_000

    func includes(_ coordinate: Coordinate, distance: Double) -> Bool {
        switch self {
        case .nearby: distance <= Self.nearbyRadius
        case .newZealand: Self.isInNewZealand(coordinate)
        case .everywhere: true
        }
    }

    /// Mainland, Stewart Island and the Chathams, by bounding box.
    static func isInNewZealand(_ c: Coordinate) -> Bool {
        guard c.lat >= -53, c.lat <= -29 else { return false }
        return c.lon >= 165 || c.lon <= -175
    }
}

/// A distance band the Saved list is grouped by, so a thousand pins read as "what is close,
/// what is a drive, what is another trip".
nonisolated enum SavedBand: Int, CaseIterable, Identifiable, Sendable, Comparable {
    case within5
    case within20
    case within50
    case within100
    case within250
    case within500
    case within1000
    case further

    var id: Int { rawValue }

    /// Upper bound in metres.
    var limit: Double {
        switch self {
        case .within5: 5_000
        case .within20: 20_000
        case .within50: 50_000
        case .within100: 100_000
        case .within250: 250_000
        case .within500: 500_000
        case .within1000: 1_000_000
        case .further: .infinity
        }
    }

    var title: String {
        switch self {
        case .within5: "Within 5 km"
        case .within20: "5 to 20 km"
        case .within50: "20 to 50 km"
        case .within100: "50 to 100 km"
        case .within250: "100 to 250 km"
        case .within500: "250 to 500 km"
        case .within1000: "500 to 1,000 km"
        case .further: "Over 1,000 km"
        }
    }

    static func band(for meters: Double) -> SavedBand {
        allCases.first { meters <= $0.limit } ?? .further
    }

    static func < (lhs: SavedBand, rhs: SavedBand) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The Saved screen's list for one scope, list filter and search.
nonisolated struct SavedListing: Sendable, Equatable {
    struct Section: Identifiable, Sendable, Equatable {
        let band: SavedBand
        let hits: [SavedItemHit]
        var id: Int { band.rawValue }
    }

    var hits: [SavedItemHit] = []
    /// Pins with no position yet (only when no list filter excludes them).
    var unplaced: [SavedItem] = []
    /// Every list name across all items, most used first, for the filter chips.
    var listNames: [String] = []
    /// Items per list, for the chips.
    var listCounts: [String: Int] = [:]
    /// How many placed items lie outside the scope, to offer widening.
    var outsideScope = 0
    /// The nearest placed item outside the scope, for "nothing nearby" states.
    var nearestOutside: SavedItemHit?
    /// Everything saved, before scope, list and search.
    var totalCount = 0
    /// True when ranked from an origin; false means alphabetical with no distances.
    var hasOrigin = false
    /// The query this listing answers, if any.
    var query = ""

    /// `hits` grouped by distance band, nearest band first.
    func sections(droppingFirst count: Int = 0) -> [Section] {
        var sections: [Section] = []
        var current: (band: SavedBand, hits: [SavedItemHit])?
        for hit in hits.dropFirst(count) {
            let band = SavedBand.band(for: hit.distanceMeters)
            if current?.band == band {
                current?.hits.append(hit)
            } else {
                if let current { sections.append(Section(band: current.band, hits: current.hits)) }
                current = (band, [hit])
            }
        }
        if let current { sections.append(Section(band: current.band, hits: current.hits)) }
        return sections
    }

    /// Ranks a snapshot of saved items off the main thread. With a query the scope is
    /// ignored: a search looks through everything, nearest first.
    @concurrent
    static func make(
        items: [SavedItem], origin: Coordinate?, scope: SavedScope, list: String?, query: String = ""
    ) async -> SavedListing {
        var listing = SavedListing()
        listing.totalCount = items.count
        listing.hasOrigin = origin != nil
        let needle = SavedItem.searchable([query.trimmingCharacters(in: .whitespacesAndNewlines)])
        listing.query = needle
        let terms = needle.split(separator: " ")
        var counts: [String: Int] = [:]
        for item in items { for name in item.listNames { counts[name, default: 0] += 1 } }
        listing.listCounts = counts
        listing.listNames = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)

        for item in items {
            if Task.isCancelled { return listing }
            if let list, !item.listNames.contains(list) { continue }
            if !terms.isEmpty, !terms.allSatisfy({ item.searchText.contains($0) }) { continue }
            guard let coordinate = item.coordinate else {
                listing.unplaced.append(item)
                continue
            }
            let distance = origin.map { Geo.distance($0, coordinate) } ?? 0
            let hit = SavedItemHit(item: item, distanceMeters: distance)
            if origin != nil, terms.isEmpty, !scope.includes(coordinate, distance: distance) {
                listing.outsideScope += 1
                if distance < listing.nearestOutside?.distanceMeters ?? .infinity { listing.nearestOutside = hit }
                continue
            }
            listing.hits.append(hit)
        }
        if origin == nil {
            listing.hits.sort { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending }
        } else {
            listing.hits.sort { $0.distanceMeters < $1.distanceMeters }
        }
        listing.unplaced.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return listing
    }
}

extension AppModel {
    /// Every saved thing as a value snapshot: saved dataset places and all own pins.
    func savedItems(in store: UserStore = .shared) -> [SavedItem] {
        var items: [SavedItem] = store.savedPlaces().compactMap { saved in
            place(id: saved.placeID).map { SavedItem(place: $0, note: saved.note) }
        }
        items += store.pinItems()
        return items
    }
}

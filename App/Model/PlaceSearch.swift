import Foundation
import Observation
import SallyCore

/// Search by name across dataset places, own pins and towns. Fully offline.
///
/// Names are folded once into a key (case, macrons and other diacritics, apostrophes and
/// punctuation removed), so "taupo" finds "Taupō" and "paknsave" finds "PAK'nSAVE". A query
/// matches when every word of it appears in the key. Matching runs off the main thread on an
/// immutable `SearchIndex`; callers debounce and cancel stale queries with `.task(id:)`.
///
/// SallyCore has no name search, so this lives app-side. The package API it stands in for:
/// `PlaceCatalog.search(_ query: String, near origin: Coordinate?, limit: Int) -> [PlaceHit]`
/// and `TownGazetteer.search(_:limit:)` with the same folding.
@Observable
final class PlaceSearch {
    static let shared = PlaceSearch()

    /// Nil until `prepare(catalog:gazetteer:)` has built it.
    private(set) var index: SearchIndex?
    @ObservationIgnored private var preparing = false

    /// Builds the index off the main thread, once.
    func prepare(catalog: PlaceCatalog, gazetteer: TownGazetteer) async {
        guard index == nil, !preparing, !catalog.isEmpty else { return }
        preparing = true
        index = await SearchIndex.build(catalog: catalog, gazetteer: gazetteer)
        preparing = false
    }
}

/// What a query found. Places and pins are nearest first when there is an origin.
nonisolated struct SearchResults: Sendable {
    var places: [PlaceHit] = []
    var pins: [SavedItemHit] = []
    var unplacedPins: [SavedItem] = []
    var towns: [Town] = []
    /// True when a town's name starts with the query ("taup" for Taupō), so towns lead.
    var townsLead = false

    var isEmpty: Bool { places.isEmpty && pins.isEmpty && unplacedPins.isEmpty && towns.isEmpty }
}

/// The folded names behind `PlaceSearch`. Immutable and `Sendable`, so queries run on the
/// concurrent pool.
nonisolated struct SearchIndex: Sendable {
    private let places: [Place]
    private let placeKeys: [String]
    private let towns: [Town]
    private let townKeys: [String]

    @concurrent
    static func build(catalog: PlaceCatalog, gazetteer: TownGazetteer) async -> SearchIndex {
        SearchIndex(
            places: catalog.places,
            placeKeys: catalog.places.map { fold([$0.name, $0.brand, $0.locality].compactMap { $0 }.joined(separator: " ")) },
            towns: gazetteer.towns,
            townKeys: gazetteer.towns.map { fold($0.name) }
        )
    }

    /// Runs a query. `pins` are the own pins as saved items; they are folded per query,
    /// which stays cheap at a few thousand.
    @concurrent
    func search(
        _ query: String, from origin: Coordinate?, pins: [SavedItem],
        placeLimit: Int = 40, townLimit: Int = 4
    ) async -> SearchResults {
        let words = Self.fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return SearchResults() }
        func matches(_ key: String) -> Bool { words.allSatisfy { key.contains($0) } }

        var results = SearchResults()

        var placeHits: [PlaceHit] = []
        for i in places.indices where matches(placeKeys[i]) {
            let place = places[i]
            let distance = origin.map { Geo.distance($0, place.coordinate) } ?? 0
            placeHits.append(PlaceHit(place: place, distanceMeters: distance))
            if Task.isCancelled { return results }
        }
        if origin != nil {
            placeHits.sort { $0.distanceMeters < $1.distanceMeters }
        } else {
            placeHits.sort { $0.place.name.localizedStandardCompare($1.place.name) == .orderedAscending }
        }
        results.places = Array(placeHits.prefix(placeLimit))

        for pin in pins where matches(Self.fold([pin.name, pin.subtitle].compactMap { $0 }.joined(separator: " "))) {
            if let coordinate = pin.coordinate {
                results.pins.append(SavedItemHit(item: pin, distanceMeters: origin.map { Geo.distance($0, coordinate) } ?? 0))
            } else {
                results.unplacedPins.append(pin)
            }
        }
        results.pins.sort { $0.distanceMeters < $1.distanceMeters }
        if results.pins.count > placeLimit { results.pins.removeSubrange(placeLimit...) }

        // Towns: names that start with the query first, then bigger places first.
        let first = words[0]
        let townMatches = towns.indices.filter { matches(townKeys[$0]) }.sorted { a, b in
            let pa = townKeys[a].hasPrefix(first), pb = townKeys[b].hasPrefix(first)
            if pa != pb { return pa }
            return (towns[a].population ?? 0) > (towns[b].population ?? 0)
        }
        results.towns = townMatches.prefix(townLimit).map { towns[$0] }
        results.townsLead = townMatches.first.map { townKeys[$0].hasPrefix(Self.fold(query)) } ?? false
        return results
    }

    /// Lower case, no diacritics ("ō" to "o"), apostrophes dropped ("PAK'nSAVE" to
    /// "paknsave"), other punctuation turned into spaces.
    static func fold(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var out = ""
        out.reserveCapacity(folded.count)
        for scalar in folded.unicodeScalars {
            if scalar == "'" || scalar == "\u{2019}" { continue }
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
            } else if out.last != " " {
                out.append(" ")
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}

import Foundation

// MARK: - Catalog

/// A place together with how far it is from where we asked.
public struct PlaceHit: Identifiable, Hashable, Sendable {
    public let place: Place
    public let distanceMeters: Double

    public var id: String { place.id }

    public init(place: Place, distanceMeters: Double) {
        self.place = place
        self.distanceMeters = distanceMeters
    }
}

/// The whole bundled dataset, held in memory. Immutable and safe to share across actors.
///
/// Building a catalog indexes it: an id dictionary and one spatial grid per `PlaceKind`, so
/// `place(id:)` is a hash lookup and `nearest` touches only the cells around the origin. Both
/// are cheap enough to run for several kinds on every location update. Build it once (it
/// takes a few milliseconds for 10,000 places) and share it.
public struct PlaceCatalog: Sendable {
    public let places: [Place]
    public let generated: String
    public let counts: [String: Int]

    private let indexByID: [String: Int]
    private let grids: [PlaceKind: SpatialGrid]

    public init(places: [Place], generated: String = "", counts: [String: Int] = [:]) {
        self.places = places
        self.generated = generated
        self.counts = counts

        var byID: [String: Int] = [:]
        byID.reserveCapacity(places.count)
        var byKind: [PlaceKind: [Int]] = [:]
        for (i, place) in places.enumerated() {
            // The first place with an id wins, matching a linear `first(where:)` scan.
            if byID[place.id] == nil { byID[place.id] = i }
            byKind[place.kind, default: []].append(i)
        }
        indexByID = byID
        var grids: [PlaceKind: SpatialGrid] = [:]
        for (kind, indices) in byKind {
            grids[kind] = SpatialGrid(indices: indices) { places[$0].coordinate }
        }
        self.grids = grids
    }

    public init(file: PlacesFile) {
        self.init(places: file.places, generated: file.generated, counts: file.counts)
    }

    /// One catalog over several files, for example `places.json` then `discover.json`.
    /// Places keep file order, so for a shared id the earlier file wins (the pipeline keeps
    /// the files' ids apart). `generated` is the first file's; `counts` are summed per source.
    public init(files: [PlacesFile]) {
        var counts: [String: Int] = [:]
        for file in files {
            counts.merge(file.counts, uniquingKeysWith: +)
        }
        self.init(places: files.flatMap(\.places), generated: files.first?.generated ?? "", counts: counts)
    }

    /// This catalog with another's places added after its own, re-indexed. See `init(files:)`.
    public func merging(_ other: PlaceCatalog) -> PlaceCatalog {
        PlaceCatalog(
            places: places + other.places,
            generated: generated.isEmpty ? other.generated : generated,
            counts: counts.merging(other.counts, uniquingKeysWith: +)
        )
    }

    /// Decodes and indexes a `places.json`. Synchronous and CPU-bound (tens of milliseconds for
    /// the full NZ file): call it off the main actor, or use `loading(from:)`.
    public static func load(from url: URL) throws -> PlaceCatalog {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try decode(data)
    }

    /// Decodes and indexes a `places.json` on the concurrent pool, never on the caller's actor.
    @concurrent
    public static func loading(from url: URL) async throws -> PlaceCatalog {
        try load(from: url)
    }

    /// Decodes several files (`places.json`, then `discover.json`) into one catalog. Same cost
    /// profile as `load(from:)`: call it off the main actor, or use `loading(from:)`.
    public static func load(from urls: [URL]) throws -> PlaceCatalog {
        let decoder = JSONDecoder()
        let files = try urls.map { try decoder.decode(PlacesFile.self, from: Data(contentsOf: $0, options: .mappedIfSafe)) }
        return PlaceCatalog(files: files)
    }

    /// Decodes several files into one catalog on the concurrent pool.
    @concurrent
    public static func loading(from urls: [URL]) async throws -> PlaceCatalog {
        try load(from: urls)
    }

    /// Decodes and indexes `places.json` bytes.
    public static func decode(_ data: Data) throws -> PlaceCatalog {
        PlaceCatalog(file: try JSONDecoder().decode(PlacesFile.self, from: data))
    }

    public static let empty = PlaceCatalog(places: [])

    public var isEmpty: Bool { places.isEmpty }

    public func place(id: String) -> Place? {
        indexByID[id].map { places[$0] }
    }

    /// A known place with its distance from `origin`, for saved places and deep links.
    public func hit(id: String, from origin: Coordinate) -> PlaceHit? {
        place(id: id).map { PlaceHit(place: $0, distanceMeters: Geo.distance(origin, $0.coordinate)) }
    }

    /// Number of places of a kind.
    public func count(of kind: PlaceKind) -> Int {
        places.lazy.filter { $0.kind == kind }.count
    }

    /// Nearest places of the given kinds, closest first. Exact: returns the same places a full
    /// scan would, with equal distances in catalog order.
    /// - Parameters:
    ///   - within: radius in metres, nil for no limit. A place exactly on the radius is kept.
    ///   - matching: extra predicate, for example "sells diesel" or "is a Snap gym".
    public func nearest(
        _ kinds: Set<PlaceKind>,
        to origin: Coordinate,
        limit: Int = 20,
        within: Double? = nil,
        matching: (@Sendable (Place) -> Bool)? = nil
    ) -> [PlaceHit] {
        ranked(kinds, from: origin, limit: limit, within: within) { place, distance in
            if let matching, !matching(place) { return nil }
            return distance
        }
    }

    /// The best places of the given kinds by a custom score, best first.
    ///
    /// - Parameters:
    ///   - within: real distance limit in metres.
    ///   - score: ranking score in metres for a place at a real distance, lower is better, or
    ///     nil to leave the place out. It must never be less than the distance it is given
    ///     (add handicaps, never subtract): that is what keeps the search exact.
    public func ranked(
        _ kinds: Set<PlaceKind>,
        from origin: Coordinate,
        limit: Int = 20,
        within: Double? = nil,
        score: (Place, Double) -> Double?
    ) -> [PlaceHit] {
        guard limit > 0 else { return [] }
        var merged: [Candidate] = []
        for kind in kinds {
            guard let grid = grids[kind] else { continue }
            merged += grid.search(from: origin, limit: limit, within: within) { index, distance in
                guard let s = score(places[index], distance) else { return nil }
                // Clamp so a careless score can never break the search's pruning.
                return max(s, distance)
            }
        }
        if kinds.count > 1 { merged.sort(by: Candidate.precedes) }
        return merged.prefix(limit).map { PlaceHit(place: places[$0.index], distanceMeters: $0.distance) }
    }
}

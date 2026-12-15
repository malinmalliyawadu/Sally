import Foundation
import SallyCore
import simd

/// One thing standing on the land: a place from the dataset or one of his own saved places.
nonisolated struct MapSpot: Identifiable, Hashable, Sendable {
    enum Target: Hashable, Sendable {
        case place(Place)
        case saved(SavedItem)
    }

    let id: String
    let target: Target
    let name: String
    let coordinate: Coordinate
    let symbol: String
    /// A camp: after dark it is a lamp.
    let isCamp: Bool
    /// An own pin decoded from a Google link: its distance reads "about".
    let isApproximate: Bool

    init(place: Place) {
        self.init(
            id: "place:\(place.id)", target: .place(place), name: place.name, coordinate: place.coordinate,
            symbol: place.kind.isDiscovery ? place.discoverySymbol : place.symbolName,
            isCamp: place.kind == .camp, isApproximate: false
        )
    }

    /// A saved dataset place stands as that place; his own pins stand as themselves. Nil for a
    /// pin with no position yet.
    init?(saved item: SavedItem) {
        guard let coordinate = item.coordinate else { return nil }
        if let place = item.place {
            self.init(place: place)
        } else {
            self.init(
                id: item.id, target: .saved(item), name: item.name, coordinate: coordinate, symbol: item.symbol,
                isCamp: false, isApproximate: item.isApproximate
            )
        }
    }

    private init(
        id: String, target: Target, name: String, coordinate: Coordinate, symbol: String, isCamp: Bool, isApproximate: Bool
    ) {
        self.id = id
        self.target = target
        self.name = name
        self.coordinate = coordinate
        self.symbol = symbol
        self.isCamp = isCamp
        self.isApproximate = isApproximate
    }

    var place: Place? {
        if case .place(let place) = target { place } else { nil }
    }
}

/// A spot on the land, or a cluster of them counted when the view is wide.
nonisolated struct MapMarker: Identifiable, Hashable, Sendable {
    /// The best spot in the cluster.
    let spot: MapSpot
    /// 1 for a single spot.
    let count: Int
    /// Where it stands: the spot, or the middle of a cluster.
    let coordinate: Coordinate

    init(spot: MapSpot, count: Int = 1, at coordinate: Coordinate? = nil) {
        self.spot = spot
        self.count = count
        self.coordinate = coordinate ?? spot.coordinate
    }

    var id: String { spot.id }
    var isCluster: Bool { count > 1 }
}

/// Everything the lens puts on the map for one moment: the ranked few that get cards, and the
/// rest in view, clustered.
nonisolated struct MapSpots: Sendable {
    /// Best first from where the ranking was asked; each has a card.
    var ranked: [MapSpot] = []
    /// What else stands in view, clustered at the span it was asked for. Never repeats a
    /// ranked spot.
    var field: [MapMarker] = []

    static let empty = MapSpots()
}

/// The lens's searches, run off the main thread. All of them read immutable snapshots: the
/// catalog, his profile, and his saved places.
nonisolated enum MapSearch {
    /// How many cards the carousel holds.
    static let cardLimit = 12
    /// Most spots fetched for the field before clustering; wide views still cover the country.
    static let fieldLimit = 4_500

    struct Input: Sendable {
        let lens: MapLens
        let catalog: PlaceCatalog
        let profile: TravelProfile
        let saved: [SavedItem]
    }

    /// The best few for the cards, ranked from `from`.
    @concurrent
    static func ranked(_ input: Input, from: Coordinate) async -> [MapSpot] {
        hits(input, near: from, limit: cardLimit, within: cardReach(input.lens)).map(\.spot)
    }

    /// Everything else in reach of `center`, clustered into cells `cellMeters` across, best
    /// spot of each cell standing for it. `exclude` are the ranked spots, which stand alone.
    @concurrent
    static func field(
        _ input: Input, center: Coordinate, radiusMeters: Double, cellMeters: Double, exclude: Set<String>,
        anchors: [MapSpot]
    ) async -> [MapMarker] {
        let found = hits(input, near: center, limit: fieldLimit, within: radiusMeters)
        let unit = cellMeters / LandGrid.metresPerUnit(lat: center.lat)
        func cell(_ c: Coordinate) -> SIMD2<Int> {
            let p = LandGrid.point(c) / unit
            return SIMD2(Int(p.x.rounded(.down)), Int(p.y.rounded(.down)))
        }
        // A ranked spot's cell is spoken for: what shares it hides behind the spot.
        let taken = Set(anchors.map { cell($0.coordinate) })
        var order: [SIMD2<Int>] = []
        var cells: [SIMD2<Int>: (spot: MapSpot, count: Int, sum: SIMD2<Double>)] = [:]
        for hit in found where !exclude.contains(hit.spot.id) {
            let key = cell(hit.spot.coordinate)
            if taken.contains(key) { continue }
            let p = LandGrid.point(hit.spot.coordinate)
            if let existing = cells[key] {
                cells[key] = (existing.spot, existing.count + 1, existing.sum + p)
            } else {
                cells[key] = (hit.spot, 1, p)
                order.append(key)
            }
        }
        return order.map { key in
            let c = cells[key]!
            // A cluster stands at the middle of what it counts, so neighbours keep apart.
            let at = c.count > 1 ? LandGrid.coordinate(c.sum / Double(c.count)) : c.spot.coordinate
            return MapMarker(spot: c.spot, count: c.count, at: at)
        }
    }

    /// How far the cards look. The needs always find the nearest one, however far; the rest
    /// stop where a recommendation stops being one.
    private static func cardReach(_ lens: MapLens) -> Double? {
        switch lens {
        case .see: 120_000
        case .yours: 200_000
        default: nil
        }
    }

    private struct Hit {
        let spot: MapSpot
        let meters: Double
    }

    private static func hits(_ input: Input, near origin: Coordinate, limit: Int, within: Double?) -> [Hit] {
        let catalog = input.catalog
        switch input.lens {
        case .see:
            return catalog.discover(near: origin, within: within, limit: limit)
                .map { Hit(spot: MapSpot(place: $0.place), meters: $0.distanceMeters) }
        case .yours:
            var found: [Hit] = []
            found.reserveCapacity(min(input.saved.count, limit))
            for item in input.saved {
                guard let spot = MapSpot(saved: item) else { continue }
                let d = Geo.distance(origin, spot.coordinate)
                if let within, d > within { continue }
                found.append(Hit(spot: spot, meters: d))
            }
            found.sort { $0.meters < $1.meters }
            return Array(found.prefix(limit))
        default:
            let category = input.lens.category!
            let hits: [PlaceHit]
            if let essential = category.essential {
                hits = catalog.answers(for: essential, near: origin, profile: input.profile, limit: limit, within: within)
            } else {
                hits = catalog.nearest([category.topUp!.kind], to: origin, limit: limit, within: within)
            }
            return hits.map { Hit(spot: MapSpot(place: $0.place), meters: $0.distanceMeters) }
        }
    }
}

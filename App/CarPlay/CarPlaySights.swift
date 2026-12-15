import Foundation
import SallyCore

/// Things to see near here by kind, for Find, worked out off the main thread from the
/// immutable catalog. The same reach as the phone's Search browse: within an hour, further
/// out for a kind with nothing that close. Only places a road goes to: the phone can say "by
/// ferry" on a place's page, but in the car choosing a row starts directions.
nonisolated enum CarPlaySights {
    /// What the lists were worked out for; they are worked out again when this changes.
    struct Key: Hashable, Sendable {
        /// Origin rounded to about a kilometre: the best things to see hardly move closer.
        let lat: Int
        let lon: Int
        let catalogCount: Int

        init(origin: Coordinate, catalogCount: Int) {
            lat = Int((origin.lat * 100).rounded())
            lon = Int((origin.lon * 100).rounded())
            self.catalogCount = catalogCount
        }
    }

    /// Every kind with something in reach, in `DiscoverSnapshot.kindOrder`, best first, as
    /// many of each as a car shows while driving.
    @concurrent
    static func make(catalog: PlaceCatalog, origin: Coordinate) async -> [CarPlayInput.Sights] {
        DiscoverSnapshot.kindOrder.compactMap { kind in
            var reach = DiscoverReach.hour
            var hits = drivable(kind, in: catalog, from: origin, reach: reach)
            while hits.isEmpty, let wider = reach.wider {
                reach = wider
                hits = drivable(kind, in: catalog, from: origin, reach: reach)
            }
            return hits.isEmpty ? nil : CarPlayInput.Sights(kind: kind, reach: reach, hits: hits)
        }
    }

    /// "Within about an hour's drive", with a little give for a rough estimate.
    static let hourReachMinutes = 75

    /// The best of a kind that a road goes to, and for the hour's reach in about an hour by
    /// that road: round the harbour, not across it.
    private static func drivable(
        _ kind: PlaceKind, in catalog: PlaceCatalog, from origin: Coordinate, reach: DiscoverReach
    ) -> [PlaceHit] {
        let near = catalog.discover(near: origin, within: reach.radiusMeters, kinds: [kind], limit: catalog.places.count)
        return Array(near.lazy.filter { hit in
            guard let minutes = Landmass.drivingMinutes(from: origin, to: hit.place.coordinate) else { return false }
            return reach != .hour || minutes <= hourReachMinutes
        }.prefix(CarPlayLimits.drivingCap))
    }
}

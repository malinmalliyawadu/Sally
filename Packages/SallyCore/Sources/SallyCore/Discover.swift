import Foundation

// MARK: - Discover

/// How Sally orders things worth seeing: notability blended with distance.
///
/// Like `CampRanking`, each place gets an effective distance, its real straight-line distance
/// plus a handicap, and places are ranked by that. The handicap shrinks as notability grows:
///
///     effective = distance + (100 - notability) * metresPerPoint
///
/// With 200 m per point, every 10 points of notability are worth 2 km of driving, so a famous
/// place (90) 12 km away ranks ahead of an unremarkable one (20) 2 km away (14 km against
/// 18 km), while a lookout next to the road still beats a museum an hour away.
/// `PlaceHit.distanceMeters` is always the real distance; the handicap only decides the order.
public enum DiscoverRanking {
    /// Handicap per notability point below 100, in metres.
    public static let metresPerPoint: Double = 200
    /// How far Discover looks by default.
    public static let defaultRadiusMeters: Double = 60_000

    /// The handicap for a notability (clamped to 0...100). A place with no sight details
    /// counts as notability 0.
    public static func handicapMeters(notability: Int?) -> Double {
        Double(100 - min(100, max(0, notability ?? 0))) * metresPerPoint
    }

    /// Real distance plus the notability handicap, in metres.
    public static func effectiveDistance(_ distanceMeters: Double, notability: Int?) -> Double {
        distanceMeters + handicapMeters(notability: notability)
    }
}

public extension PlaceCatalog {
    /// Things worth seeing near `origin`, best first by `DiscoverRanking`.
    ///
    /// Only discovery kinds are considered, so the essentials and top-ups never appear here,
    /// and nothing here changes what `nearest` or `answers` return for them.
    ///
    /// - Parameters:
    ///   - within: real distance limit in metres, nil for no limit.
    ///   - kinds: discovery kinds to include; essential kinds in the set are ignored.
    ///   - minimumNotability: leave out places scored below this.
    func discover(
        near origin: Coordinate,
        within: Double? = DiscoverRanking.defaultRadiusMeters,
        kinds: Set<PlaceKind> = PlaceKind.discoveryKinds,
        minimumNotability: Int = 0,
        limit: Int = 20
    ) -> [PlaceHit] {
        ranked(kinds.filter(\.isDiscovery), from: origin, limit: limit, within: within) { place, distance in
            let notability = place.sight?.notability ?? 0
            guard notability >= minimumNotability else { return nil }
            return DiscoverRanking.effectiveDistance(distance, notability: notability)
        }
    }
}

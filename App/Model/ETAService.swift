import CoreLocation
import MapKit
import Observation
import SallyCore

/// A drive time, either from Maps or estimated offline.
struct DriveTime: Hashable, Sendable {
    let minutes: Int
    /// True when estimated offline, not a Maps ETA. The UI says "about".
    let isApproximate: Bool
    /// Set when minutes would mislead: "by ferry" across water, "no road" into Fiordland,
    /// "overseas" for a pin in another country.
    var instead: String?

    /// "12 min" from Maps, "about 12 min" when estimated, or why there is no drive time.
    var label: String {
        if let instead { return instead }
        let text = Format.duration(minutes: minutes)
        return isApproximate ? "about \(text)" : text
    }

    /// Offline estimate from the straight-line distance, when only that is known.
    static func estimate(meters: Double) -> DriveTime {
        DriveTime(minutes: Geo.roughDriveMinutes(distanceMeters: meters), isApproximate: true)
    }

    /// Offline estimate between two points, round the mountains and never across the sea.
    static func estimate(from origin: Coordinate, to destination: Coordinate) -> DriveTime {
        guard SavedScope.isInNewZealand(origin) == SavedScope.isInNewZealand(destination) else {
            return DriveTime(minutes: 0, isApproximate: true, instead: "overseas")
        }
        guard let minutes = Landmass.drivingMinutes(from: origin, to: destination) else {
            let sameLand = Landmass.of(origin) == Landmass.of(destination)
            return DriveTime(minutes: 0, isApproximate: true, instead: sameLand ? "no road" : "by ferry")
        }
        return DriveTime(minutes: minutes, isApproximate: true)
    }
}

/// Drive-time ETAs from MapKit for a handful of top places, cached and rate limited.
///
/// Call `driveTime(to:from:)` anywhere; it never blocks and always returns something: a cached
/// Maps ETA when one is fresh for roughly this origin, otherwise the offline estimate marked
/// approximate. `refresh(_:from:)` fetches ETAs for the first few hits in the background;
/// failures and no signal are silent.
@Observable
final class ETAService {
    static let shared = ETAService()

    /// ETAs stay valid while the origin is within this many metres of where they were asked.
    static let validRadius: Double = 600
    /// ...and for this long.
    static let validFor: TimeInterval = 15 * 60
    /// At most this many places per refresh.
    static let batchSize = 6
    /// At most this many MapKit requests in any rolling minute (MapKit throttles at about 50).
    static let requestsPerMinute = 24

    private struct Entry {
        let minutes: Int
        let origin: Coordinate
        let fetched: Date
    }

    private var cache: [String: Entry] = [:]
    private var inFlight: Set<String> = []
    private var requestLog: [Date] = []

    func driveTime(to hit: PlaceHit, from origin: Coordinate?) -> DriveTime {
        if let origin, let entry = cache[hit.id], isFresh(entry, for: origin) {
            return DriveTime(minutes: entry.minutes, isApproximate: false)
        }
        guard let origin else { return .estimate(meters: hit.distanceMeters) }
        return .estimate(from: origin, to: hit.place.coordinate)
    }

    /// Fetches Maps ETAs for the first `batchSize` hits that do not have a fresh one.
    func refresh(_ hits: [PlaceHit], from origin: Coordinate) async {
        let wanted = hits.filter { hit in
            !inFlight.contains(hit.id) && !(cache[hit.id].map { isFresh($0, for: origin) } ?? false)
        }
        for hit in wanted.prefix(Self.batchSize) {
            guard !Task.isCancelled, allowRequest() else { return }
            inFlight.insert(hit.id)
            defer { inFlight.remove(hit.id) }
            guard let seconds = await Self.fetchETA(from: origin, to: hit.place.coordinate) else {
                // No signal or Maps declined: stop for now, estimates stand.
                return
            }
            cache[hit.id] = Entry(minutes: max(1, Int((seconds / 60).rounded())), origin: origin, fetched: Date())
        }
    }

    private func isFresh(_ entry: Entry, for origin: Coordinate) -> Bool {
        Date().timeIntervalSince(entry.fetched) < Self.validFor
            && Geo.distance(entry.origin, origin) < Self.validRadius
    }

    private func allowRequest() -> Bool {
        let cutoff = Date().addingTimeInterval(-60)
        requestLog.removeAll { $0 < cutoff }
        guard requestLog.count < Self.requestsPerMinute else { return false }
        requestLog.append(Date())
        return true
    }

    private static func fetchETA(from origin: Coordinate, to destination: Coordinate) async -> TimeInterval? {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: origin.lat, longitude: origin.lon), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: destination.lat, longitude: destination.lon), address: nil)
        request.transportType = .automobile
        do {
            return try await MKDirections(request: request).calculateETA().expectedTravelTime
        } catch {
            return nil
        }
    }
}

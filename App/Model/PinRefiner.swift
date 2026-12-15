import CoreLocation
import Foundation
import MapKit
import Observation
import OSLog
import SallyCore
import UIKit

/// Pinpoints Malin's imported pins in the background, quietly, when there is signal.
///
/// Most imported pins have only an approximate position decoded from Google's place id. For
/// each pin waiting (`PinRefineState.pending`) the refiner makes one MapKit lookup:
/// - approximate, with a name: a local search for the name near the rough point, accepted
///   only when `PinMatching` finds a convincing name within a few km; the pin becomes exact;
/// - no position: a search for the name (and address) anywhere, accepted only when the
///   match is strong and unambiguous;
/// - no name: a reverse geocode of its position, which names it.
/// Anything that finds nothing is marked `unmatched` and listed in Places to check.
///
/// It is throttled well under MapKit's limits (one lookup every few seconds, about 17 a
/// minute; MapKit allows about 50), backs off when MapKit says it is busy, pauses offline
/// and in the background, works nearest the van first with New Zealand before overseas,
/// and resumes across launches because its state lives on each pin. In the simulator it
/// makes no lookups unless `-sallyRefine <n>` allows n.
@Observable
final class PinRefiner {
    static let shared = PinRefiner()

    /// Counts for the status line.
    struct Status: Equatable {
        /// Pins that needed pinpointing at some point (everything not `notNeeded`).
        var total = 0
        /// Pins settled: pinpointed, left to check, or skipped.
        var done = 0
        var pending = 0
        /// Pins Sally looked for and could not find, still to check.
        var unmatched = 0
    }

    /// True while a lookup loop is allowed to run: online, in the foreground, budget left.
    private(set) var isActive = false
    /// The name being looked up now, for accessibility and debugging.
    private(set) var current: String?

    @ObservationIgnored private let store: UserStore
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var sleeper: Task<Void, Never>?
    @ObservationIgnored private var isForeground = true
    @ObservationIgnored private var budget: Int
    @ObservationIgnored private var backoff: Duration = .zero
    @ObservationIgnored private var statusCache: (revision: Int, status: Status)?
    private static let log = Logger(subsystem: "nz.malin.sally", category: "refine")

    /// Pause between lookups.
    static let interval: Duration = .milliseconds(3_500)

    init(store: UserStore = .shared) {
        self.store = store
        #if targetEnvironment(simulator)
        budget = LaunchOptions.current.refineLimit ?? 0
        #else
        budget = LaunchOptions.current.refineLimit ?? .max
        #endif
    }

    /// Starts the background loop. Safe to call more than once.
    func start() {
        guard loop == nil else { return }
        isForeground = UIApplication.shared.applicationState != .background
        let center = NotificationCenter.default
        Task { [weak self] in
            for await _ in center.notifications(named: UIApplication.didBecomeActiveNotification) {
                self?.isForeground = true
                self?.wake()
            }
        }
        Task { [weak self] in
            for await _ in center.notifications(named: UIApplication.didEnterBackgroundNotification) {
                self?.isForeground = false
            }
        }
        loop = Task { [weak self] in await self?.run() }
    }

    /// Ends a wait early: new pins arrived, signal came back, Malin asked to retry.
    func wake() {
        sleeper?.cancel()
    }

    var status: Status {
        if let statusCache, statusCache.revision == store.revision { return statusCache.status }
        var status = Status()
        for item in store.pinItems() {
            switch item.refineState {
            case .notNeeded: continue
            case .pending: status.pending += 1
            case .refined, .skipped: status.done += 1
            case .unmatched: status.done += 1; status.unmatched += 1
            }
            status.total += 1
        }
        statusCache = (store.revision, status)
        return status
    }

    /// Pins Sally could not pinpoint or place, for Places to check.
    func pinsToCheck() -> [SavedItem] {
        store.pinItems().filter { $0.refineState == .unmatched }
    }

    // MARK: Malin's choices

    /// Leaves a pin as it is: approximate, or unplaced. It drops off Places to check.
    func skip(_ key: String) {
        store.editPin(key: key) { $0.refineState = .skipped }
    }

    func skipAll() {
        for item in pinsToCheck() { skip(item.pinKeyValue) }
    }

    /// Looks again, optionally with different words.
    func retry(_ key: String, query: String? = nil) {
        store.editPin(key: key) { pin in
            if let query = query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
                pin.refineQuery = query
            }
            pin.refineAttempts = 0
            if pin.geocodeState == .failed { pin.geocodeState = .needsGeocoding }
            pin.refineState = .pending
        }
        if budget == 0 { budget = 1 } // An explicit retry is always worth one lookup.
        wake()
    }

    // MARK: Loop

    private func run() async {
        while !Task.isCancelled {
            let online = Connectivity.shared.isOnline
            isActive = online && isForeground && budget > 0 && status.pending > 0
            guard isActive, let target = nextTarget() else {
                current = nil
                await pause(.seconds(online ? 30 : 15))
                continue
            }
            current = target.name
            budget -= 1
            let outcome = await lookUp(target)
            apply(outcome, to: target)
            current = nil
            let wait = backoff > .zero ? backoff : Self.interval
            await pause(wait)
        }
    }

    private func pause(_ duration: Duration) async {
        let task = Task { _ = try? await Task.sleep(for: duration) }
        sleeper = task
        await task.value
    }

    /// One lookup's worth of work, copied out of SwiftData.
    struct Target: Sendable {
        enum Kind: Sendable {
            case refine(query: String, near: Coordinate)
            case place(query: String, countryCode: String?)
            case name(Coordinate, approximate: Bool)
        }

        let key: String
        let name: String
        let isUnnamed: Bool
        let kind: Kind
    }

    /// The most useful pending pin: New Zealand before overseas, then nearest the origin.
    private func nextTarget() -> Target? {
        let origin = AppModel.shared.origin
        var best: (rank: (Int, Double), key: String)?
        for item in store.pinItems() where item.refineState == .pending {
            let nz = item.coordinate.map(SavedScope.isInNewZealand) ?? false
            let distance = pair(origin, item.coordinate).map { Geo.distance($0.0, $0.1) } ?? .greatestFiniteMagnitude
            let rank = (nz ? 0 : (item.coordinate == nil ? 2 : 1), distance)
            if best == nil || rank < best!.rank, let key = item.pinKeyValue.nilIfEmpty { best = (rank, key) }
        }
        guard let key = best?.key, let pin = store.pin(key: key) else { return nil }
        let query = pin.refineQuery
        let kind: Target.Kind
        if let coordinate = pin.coordinate {
            if pin.accuracy == .approximate, let query {
                kind = .refine(query: query, near: coordinate)
            } else if pin.name.isEmpty {
                kind = .name(coordinate, approximate: pin.accuracy == .approximate)
            } else {
                // Nothing left to do: settle it.
                store.editPin(key: key) { $0.refineState = .notNeeded }
                return nextTarget()
            }
        } else if let query {
            kind = .place(query: query, countryCode: pin.countryCode)
        } else {
            store.editPin(key: key) { $0.refineState = .unmatched; $0.geocodeState = .failed }
            return nextTarget()
        }
        return Target(key: key, name: pin.name, isUnnamed: pin.name.isEmpty, kind: kind)
    }

    enum Outcome: Sendable {
        case found(Coordinate, address: String?)
        case named(String)
        case notFound
        /// MapKit asked us to slow down.
        case throttled
        /// No signal or a server error: try again later.
        case transient
    }

    private func lookUp(_ target: Target) async -> Outcome {
        do {
            switch target.kind {
            case .refine(let query, let near):
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.region = MKCoordinateRegion(center: near.clCoordinate, latitudinalMeters: 16_000, longitudinalMeters: 16_000)
                request.resultTypes = [.pointOfInterest, .address]
                let items = try await MKLocalSearch(request: request).start().mapItems
                let candidates = items.map { PinMatching.Candidate(name: $0.name ?? "", coordinate: Coordinate($0.location.coordinate)) }
                let match = target.isUnnamed
                    ? PinMatching.bestAddress(near: near, among: candidates)
                    : PinMatching.best(for: target.name, near: near, among: candidates)
                Self.log.debug("Refine: \(items.count) results, match \(match != nil)")
                guard let match else { return .notFound }
                let address = items.first { Coordinate($0.location.coordinate) == match.candidate.coordinate }?.address?.shortAddress
                return .found(match.candidate.coordinate, address: address)
            case .place(let query, _):
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.resultTypes = [.pointOfInterest, .address]
                let items = try await MKLocalSearch(request: request).start().mapItems
                let candidates = items.map { PinMatching.Candidate(name: $0.name ?? "", coordinate: Coordinate($0.location.coordinate)) }
                let match = target.isUnnamed
                    ? PinMatching.bestAddress(near: nil, among: candidates)
                    : PinMatching.best(for: target.name, near: nil, among: candidates)
                guard let match else { return .notFound }
                return .found(match.candidate.coordinate, address: nil)
            case .name(let coordinate, _):
                guard let request = MKReverseGeocodingRequest(location: coordinate.clLocation) else { return .notFound }
                let items = try await request.mapItems
                guard let item = items.first else { return .notFound }
                let name = item.name ?? item.address?.shortAddress ?? item.addressRepresentations?.cityWithContext
                guard let name, !name.isEmpty else { return .notFound }
                return .named(name)
            }
        } catch let error as MKError where error.code == .loadingThrottled {
            return .throttled
        } catch let error as MKError where error.code == .placemarkNotFound {
            return .notFound
        } catch {
            let nsError = error as NSError
            if nsError.domain == MKError.errorDomain, nsError.code == MKError.Code.placemarkNotFound.rawValue { return .notFound }
            return .transient
        }
    }

    private func apply(_ outcome: Outcome, to target: Target) {
        switch outcome {
        case .found(let coordinate, let address):
            backoff = .zero
            store.editPin(key: target.key) { pin in
                pin.coordinate = coordinate
                pin.accuracy = .exact
                pin.geocodeState = .resolved
                if (pin.address ?? "").isEmpty, let address { pin.address = address }
                pin.refineState = .refined
            }
        case .named(let name):
            backoff = .zero
            store.editPin(key: target.key) { pin in
                pin.name = name
                // A name worked out from a rough position says where it is, not what it is,
                // so an approximate pin still wants a look.
                pin.refineState = pin.accuracy == .approximate ? .unmatched : .refined
            }
        case .notFound:
            backoff = .zero
            store.editPin(key: target.key) { pin in
                pin.refineState = .unmatched
                if pin.coordinate == nil { pin.geocodeState = .failed }
            }
        case .throttled:
            budget += 1
            backoff = backoff == .zero ? .seconds(90) : min(backoff * 2, .seconds(900))
            Self.log.notice("MapKit throttled the refiner; waiting \(self.backoff.components.seconds) s")
        case .transient:
            backoff = backoff == .zero ? .seconds(30) : min(backoff * 2, .seconds(600))
            store.editPin(key: target.key) { pin in
                pin.refineAttempts += 1
                if pin.refineAttempts >= 3 { pin.refineState = .unmatched }
            }
        }
    }
}

extension SavedItem {
    /// `SavedPin.key` for an own pin, empty for a dataset place.
    var pinKeyValue: String {
        if case .pin(let key) = source { key } else { "" }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

private extension Coordinate {
    init(_ location: CLLocationCoordinate2D) {
        self.init(lat: location.latitude, lon: location.longitude)
    }

    var clLocation: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

extension Coordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

private func pair(_ a: Coordinate?, _ b: Coordinate?) -> (Coordinate, Coordinate)? {
    guard let a, let b else { return nil }
    return (a, b)
}

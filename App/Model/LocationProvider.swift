import CoreLocation
import Observation
import SallyCore

/// Where Sally is, from CoreLocation. One shared instance serves the phone and CarPlay scenes.
///
/// Tuned for driving: hundred-metre accuracy, a 150 m distance filter and the automotive
/// activity type, so the dashboard updates as the van moves without draining the battery.
/// Ask with `start()`; read `state` and `coordinate`, or `await` changes through
/// `updates()`. Denied and restricted states are first class: the UI offers a town instead.
@Observable
final class LocationProvider: NSObject {
    enum State: Equatable {
        /// `start()` not called yet.
        case idle
        /// Permission asked and not answered yet. The prompt only shows on the phone, so a
        /// car screen says to open Sally there.
        case awaitingPermission
        /// Allowed, waiting for a first fix.
        case locating
        case located
        case denied
        case restricted
        /// Location services failed for another reason; keep the last fix if there is one.
        case unavailable
    }

    static let shared = LocationProvider()

    private(set) var state: State = .idle
    private(set) var coordinate: Coordinate?
    /// True while `coordinate` is the system's last known position from before this launch,
    /// not a fresh fix. Screens say so ("Last known location").
    private(set) var isLastKnown = false
    /// True once Sally has waited `patience` for a first fix without one. Clears when a fix
    /// arrives, so screens recover on their own.
    private(set) var waitedLong = false

    /// How long to wait for a first fix before saying there is none yet.
    static let patience: Duration = .seconds(20)
    private var patienceTask: Task<Void, Never>?

    private let manager = CLLocationManager()
    private let pinned = LaunchOptions.current.pinnedLocation
    private var continuations: [UUID: AsyncStream<Coordinate>.Continuation] = [:]

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 150
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = true
        if let pinned {
            coordinate = pinned
            state = .located
        }
    }

    /// True when the user has turned location off for Sally, or a profile blocks it.
    var isBlocked: Bool { state == .denied || state == .restricted }

    /// Requests permission if needed and starts updates. Safe to call more than once.
    func start() {
        guard pinned == nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            state = .awaitingPermission
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            beginLocating()
        case .denied:
            state = .denied
        case .restricted:
            state = .restricted
        @unknown default:
            state = .unavailable
        }
    }

    /// Stops updates, for example when the app goes to the background.
    func stop() {
        guard pinned == nil else { return }
        manager.stopUpdatingLocation()
    }

    /// Each new fix as it arrives. Starts with the current fix if there is one.
    func updates() -> AsyncStream<Coordinate> {
        AsyncStream { continuation in
            let id = UUID()
            continuations[id] = continuation
            if let coordinate { continuation.yield(coordinate) }
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in self?.continuations[id] = nil }
            }
        }
    }

    /// Starts updates. Until the first fresh fix, the system's last known position stands in
    /// (flagged `isLastKnown`), and after `patience` without any position `waitedLong` is set.
    private func beginLocating() {
        if coordinate == nil {
            if let cached = manager.location, cached.horizontalAccuracy >= 0 {
                publish(cached, isLastKnown: true)
            } else {
                state = .locating
                startPatience()
            }
        }
        manager.startUpdatingLocation()
    }

    private func startPatience() {
        patienceTask?.cancel()
        patienceTask = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled, let self, self.coordinate == nil else { return }
            self.waitedLong = true
        }
    }

    private func publish(_ location: CLLocation, isLastKnown: Bool = false) {
        let next = Coordinate(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        coordinate = next
        state = .located
        self.isLastKnown = isLastKnown
        waitedLong = false
        patienceTask?.cancel()
        for continuation in continuations.values { continuation.yield(next) }
    }
}

extension LocationProvider: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            guard pinned == nil else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                // Only once `start()` asked for it. The trip recorder shares this
                // authorisation, and a background relaunch to deliver a visit must not start
                // location updates.
                if state != .idle { beginLocating() }
            case .denied:
                state = .denied
            case .restricted:
                state = .restricted
            case .notDetermined:
                if state == .idle || state == .locating { state = .awaitingPermission }
            @unknown default:
                state = .unavailable
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last(where: { $0.horizontalAccuracy >= 0 }) else { return }
        MainActor.assumeIsolated { publish(latest) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let code = (error as? CLError)?.code
        MainActor.assumeIsolated {
            if code == .denied {
                state = .denied
            } else if code != .locationUnknown, coordinate == nil {
                state = .unavailable
            }
        }
    }
}

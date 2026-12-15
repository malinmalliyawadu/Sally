import CoreLocation
import Observation
import SallyCore
import UIKit

/// Notes where the van stops, by itself, with CoreLocation's visit monitoring.
///
/// Visits are the system's own "arrived somewhere, left again" events, worked out by the
/// phone from Wi-Fi, cell and motion data. They cost almost no battery, need no continuous
/// GPS, no location background mode and show no blue indicator, and the system relaunches
/// Sally in the background to deliver one. Each delivery stores the visit and recomputes the
/// log, nothing more (see `TripLog.ingest`). Significant-change monitoring is not used: it
/// would wake the app every few hundred metres while driving and adds nothing to where he
/// slept. Visit monitoring needs Always permission.
///
/// Nothing is asked until he turns the trip log on from a screen that explains it:
/// `turnOn()` asks When In Use first, then Always, and sends him to Settings when the system
/// will not ask again. `turnOff()` stops monitoring and keeps the log.
///
/// The shared instance must exist before `application(_:didFinishLaunchingWithOptions:)`
/// returns, so a background relaunch delivers its visit: `SallyAppDelegate` calls `wake()`.
@Observable
final class TripRecorder: NSObject {
    /// What the system has allowed.
    enum Permission: Equatable, Sendable {
        case notAsked
        case whenInUse
        case always
        case denied
        /// Blocked by a profile or parental controls; he cannot change it in Settings.
        case restricted
    }

    /// What the trip log screen shows.
    enum State: Equatable, Sendable {
        /// Not turned on (or turned off). Nothing is recorded and nothing has been asked.
        case off
        /// A permission prompt is on screen.
        case asking
        /// On, but only allowed While Using, so nights are not noted. `canAsk` is true when
        /// the system will still show its Always prompt; otherwise it is a trip to Settings.
        case needsAlways(canAsk: Bool)
        /// On and recording.
        case recording
        /// On and allowed Always, but Precise Location is off, so visits are kilometres out.
        case needsPrecise
        /// On, but location is off for Sally (or for the phone). A trip to Settings.
        case denied
        /// On, but location is blocked by a profile. Nothing he can do in Sally.
        case restricted
    }

    static let shared = TripRecorder()

    private(set) var permission: Permission = .notAsked
    private(set) var isPrecise = true
    private(set) var state: State = .off
    /// He turned the trip log on.
    private(set) var isOn: Bool
    /// When recording last started. A visit the system says began earlier counts from here.
    private(set) var recordingSince: Date?
    /// When he turned it off, while it is off.
    private(set) var recordingEnded: Date?

    private let manager = CLLocationManager()
    private let defaults: UserDefaults
    private var asking = false
    private var askedForAlways: Bool
    /// Asked When In Use as the first step of `turnOn()`; ask Always as soon as it is given.
    private var wantsAlways = false
    private var isMonitoring = false

    private enum Key {
        static let isOn = "trip.isOn"
        static let askedForAlways = "trip.askedForAlways"
        static let recordingSince = "trip.recordingSince"
        static let recordingEnded = "trip.recordingEnded"
    }

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: Key.isOn)
        askedForAlways = defaults.bool(forKey: Key.askedForAlways)
        recordingSince = defaults.object(forKey: Key.recordingSince) as? Date
        recordingEnded = defaults.object(forKey: Key.recordingEnded) as? Date
        super.init()
        manager.delegate = self
        readAuthorization()
        NotificationCenter.default.addObserver(
            self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    /// Call at launch, before `didFinishLaunching` returns. Creating the shared instance sets
    /// the location manager's delegate, which is what lets a background relaunch deliver its
    /// visit; this also resumes monitoring if it is on.
    func wake() {
        update()
    }

    /// Turns the trip log on and asks for the next permission it needs.
    func turnOn() {
        if !isOn {
            isOn = true
            defaults.set(true, forKey: Key.isOn)
            recordingEnded = nil
            defaults.removeObject(forKey: Key.recordingEnded)
            // Set again when monitoring actually starts.
            recordingSince = nil
            defaults.removeObject(forKey: Key.recordingSince)
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            asking = true
            wantsAlways = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            if askedForAlways {
                openSettings()
            } else {
                askForAlways()
            }
        case .authorizedAlways:
            if manager.accuracyAuthorization == .reducedAccuracy { openSettings() }
        case .denied:
            openSettings()
        case .restricted:
            break
        @unknown default:
            break
        }
        update()
    }

    /// Stops noting nights. The log is kept; an unfinished visit ends now.
    func turnOff() {
        guard isOn else { return }
        isOn = false
        defaults.set(false, forKey: Key.isOn)
        let now = AppClock.now
        recordingEnded = now
        defaults.set(now, forKey: Key.recordingEnded)
        update()
        TripLog.shared.recordingStopped(at: now)
    }

    /// Recording starts again from now (after the log is erased).
    func restartClock() {
        guard isMonitoring else { return }
        let now = AppClock.now
        recordingSince = now
        defaults.set(now, forKey: Key.recordingSince)
    }

    // MARK: State

    /// The screen state for a set of facts. Pure, for tests.
    static func state(isOn: Bool, permission: Permission, isPrecise: Bool, asking: Bool, canAskAlways: Bool) -> State {
        guard isOn else { return .off }
        if asking { return .asking }
        switch permission {
        case .notAsked: return .needsAlways(canAsk: true)
        case .whenInUse: return .needsAlways(canAsk: canAskAlways)
        case .always: return isPrecise ? .recording : .needsPrecise
        case .denied: return .denied
        case .restricted: return .restricted
        }
    }

    private func readAuthorization() {
        permission = switch manager.authorizationStatus {
        case .notDetermined: .notAsked
        case .authorizedWhenInUse: .whenInUse
        case .authorizedAlways: .always
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
        isPrecise = manager.accuracyAuthorization == .fullAccuracy
    }

    /// Recomputes the state and starts or stops monitoring to match.
    private func update() {
        readAuthorization()
        state = Self.state(isOn: isOn, permission: permission, isPrecise: isPrecise, asking: asking, canAskAlways: !askedForAlways)
        if state == .recording {
            guard !isMonitoring else { return }
            // Starting again on every launch is how a relaunch keeps receiving visits.
            manager.startMonitoringVisits()
            isMonitoring = true
            if recordingSince == nil {
                let now = AppClock.now
                recordingSince = now
                defaults.set(now, forKey: Key.recordingSince)
            }
        } else {
            manager.stopMonitoringVisits()
            isMonitoring = false
        }
    }

    private func askForAlways() {
        asking = true
        askedForAlways = true
        defaults.set(true, forKey: Key.askedForAlways)
        manager.requestAlwaysAuthorization()
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// A prompt that was dismissed without changing anything sends no callback; coming back
    /// to the app is the sign it is gone.
    @objc private func didBecomeActive() {
        if asking {
            asking = false
            update()
        }
    }

    private func authorizationChanged() {
        let status = manager.authorizationStatus
        if status != .notDetermined { asking = false }
        if status == .authorizedWhenInUse, wantsAlways, isOn, !askedForAlways {
            wantsAlways = false
            askForAlways()
        } else if status != .notDetermined {
            wantsAlways = false
        }
        update()
    }

    private func visited(_ report: TripVisitReport) {
        guard isOn else { return }
        var report = report
        // The visit began before recording did: count it from when recording started.
        if report.arrival == nil, let recordingSince, (report.departure ?? .distantFuture) >= recordingSince {
            report.arrival = recordingSince
        }
        TripLog.shared.ingest(report)
    }
}

extension TripRecorder: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { authorizationChanged() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let report = TripVisitReport(
            coordinate: Coordinate(lat: visit.coordinate.latitude, lon: visit.coordinate.longitude),
            accuracy: visit.horizontalAccuracy,
            arrival: visit.arrivalDate == .distantPast ? nil : visit.arrivalDate,
            departure: visit.departureDate == .distantFuture ? nil : visit.departureDate
        )
        MainActor.assumeIsolated { visited(report) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Visit monitoring retries by itself; a denial arrives as an authorisation change.
    }
}

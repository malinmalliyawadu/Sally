import Foundation
import Observation
import SallyCore
import UIKit

/// The trip log: every night Sally noted, as stays, newest first, with the trail and the
/// distance along it. What the Trip screens read. Cheap to read: everything is a value
/// snapshot rebuilt only when visits arrive, he edits something, the dataset loads or the
/// app comes to the front.
///
/// The rules for what counts as a night are in `TripRules` (SallyCore). Edits are his: a
/// recompute never renames, re-notes, unhides or brings back a stay he deleted.
@Observable
final class TripLog {
    /// One stay, as the log shows it.
    struct Stay: Identifiable, Hashable, Sendable {
        let id: String
        /// Counted nights, oldest first: "Night 41", "Nights 41 to 43".
        let nightNumbers: ClosedRange<Int>
        let nights: Int
        /// The first night, named by its evening.
        let firstNight: TripDay
        /// When he got there (9 pm on the first night for a stay added by hand).
        let arrival: Date
        let coordinate: Coordinate
        /// What to call it: his name, else the camp, his pin or "Near <town>". Empty only
        /// before the dataset has ever loaded.
        let name: String
        /// True when `name` is the one he gave it.
        let isNamedByUser: Bool
        /// The place in the dataset it is at, matched or chosen.
        let placeID: String?
        /// He chose the place.
        let placeIsUserSet: Bool
        let note: String?
        let isManual: Bool
        /// Its last night is tonight, still going.
        let isTonight: Bool
        /// Nights before it with nothing recorded: shown as a gap, never guessed.
        let unrecordedNightsBefore: Int

        /// "Night 41" or "Nights 41 to 43".
        var nightsLabel: String { TripLedger.nightsLabel(nightNumbers) }
    }

    /// A stay he hid, so he can bring it back.
    struct HiddenStay: Identifiable, Hashable, Sendable {
        let id: String
        let firstNight: TripDay
        let nights: Int
        let coordinate: Coordinate
        let name: String
    }

    static let shared = TripLog(archive: TripArchive(container: UserStore.shared.container), recorder: .shared)

    /// Newest first.
    private(set) var stays: [Stay] = []
    private(set) var hiddenStays: [HiddenStay] = []
    /// Nights counted, tonight included while it is in progress.
    private(set) var nightCount = 0
    /// Stays and daytime stops in order, oldest first.
    private(set) var trail: [Coordinate] = []
    /// "at least 1,240 km": the straight lines from stop to stop added up and rounded down,
    /// so it never claims more than he drove. Nil until there is a kilometre to report.
    private(set) var distanceText: String?
    /// Tonight's stay while it is in progress.
    private(set) var tonight: Stay?
    /// Places worth seeing that he stopped at for 20 minutes or more, so Today can stop
    /// suggesting them.
    private(set) var visitedPlaceIDs: Set<String> = []

    /// Permission and recording, for the screen that turns it on.
    var state: TripRecorder.State {
        #if DEBUG
        if recorder != nil, let forced = Self.forcedState { return forced }
        #endif
        return recorder?.state ?? .off
    }

    #if DEBUG
    /// `-sallyTripState`: the state the Trip screen shows, whatever the permission is.
    private static let forcedState: TripRecorder.State? = {
        switch LaunchOptions.current.tripState {
        case "off": .off
        case "asking": .asking
        case "needsalways": .needsAlways(canAsk: true)
        case "needsalwayssettings": .needsAlways(canAsk: false)
        case "recording": .recording
        case "needsprecise": .needsPrecise
        case "denied": .denied
        case "restricted": .restricted
        default: nil
        }
    }()
    #endif

    private let archive: TripArchive
    private let recorder: TripRecorder?
    private let now: () -> Date
    @ObservationIgnored private var analysis = TripAnalysis()
    @ObservationIgnored private var namedWithDataset = false

    init(archive: TripArchive, recorder: TripRecorder?, now: @escaping () -> Date = { AppClock.now }) {
        self.archive = archive
        self.recorder = recorder
        self.now = now
        #if DEBUG
        if recorder != nil, LaunchOptions.current.clearTrip { archive.eraseSeed() }
        #endif
        recompute()
        guard recorder != nil else { return }
        watchDataset()
        NotificationCenter.default.addObserver(
            self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    // MARK: Recording

    /// Turns the trip log on: asks When In Use, then Always. See `TripRecorder.turnOn()`.
    func turnOn() { recorder?.turnOn() }

    /// Stops noting nights and keeps the log.
    func turnOff() { recorder?.turnOff() }

    /// Deletes the whole log: every visit and stay. Recording stays as it was.
    func eraseTrip() {
        archive.eraseReal()
        recorder?.restartClock()
        recompute()
    }

    /// A visit from the recorder: store it, recompute, done. Runs in a background wake too,
    /// so it touches nothing but the trip records.
    func ingest(_ report: TripVisitReport) {
        archive.record(report, receivedAt: now())
        recompute()
    }

    /// Recording was turned off at `date`: an unfinished visit ends there.
    func recordingStopped(at date: Date) {
        archive.closeOpenVisits(at: date)
        recompute()
    }

    /// Works everything out again from the stored visits.
    func recompute() {
        analysis = archive.recompute(now: now(), recordingEnded: recorder?.recordingEnded)
        rebuild()
    }

    // MARK: Editing

    /// Renames a stay. Nil or blank goes back to the automatic name.
    func rename(_ id: String, to name: String?) {
        archive.edit(id, now: now()) { $0.name = Self.cleaned(name) }
        rebuild()
    }

    /// Sets or clears a stay's note.
    func setNote(_ note: String?, for id: String) {
        archive.edit(id, now: now()) { $0.note = Self.cleaned(note) }
        rebuild()
    }

    /// Hides a stay from the log and the count, or brings it back.
    func setHidden(_ hidden: Bool, for id: String) {
        archive.edit(id, now: now()) { $0.isHidden = hidden }
        rebuild()
    }

    /// Deletes a stay. One he added by hand is removed; one Sally noted is marked deleted so
    /// it never comes back. `restore(_:)` undoes it.
    func delete(_ id: String) {
        guard let stay = archive.stay(id) else { return }
        if stay.isManual {
            archive.delete(stay)
        } else {
            archive.edit(id, now: now()) { $0.deletedAt = self.now() }
        }
        rebuild()
    }

    /// Undoes `delete(_:)` for a stay Sally noted.
    func restore(_ id: String) {
        archive.edit(id, now: now()) { $0.deletedAt = nil }
        recompute()
    }

    /// Fixes the place a stay was at, moving it there. Nil goes back to the automatic match
    /// and position.
    func setPlace(_ placeID: String?, for id: String) {
        let place = placeID.flatMap { naming()?.catalog.place(id: $0) }
        archive.edit(id, now: now()) { stay in
            if let place {
                stay.placeID = place.id
                stay.placeIsUserSet = true
                stay.latitude = place.lat
                stay.longitude = place.lon
                stay.autoName = place.name
            } else {
                stay.placeIsUserSet = false
                stay.placeID = nil
            }
        }
        recompute()
    }

    /// Adds a stay by hand: nights Sally missed, or a night he wants counted. It wins over
    /// anything Sally noted on the same nights. Returns its id.
    @discardableResult
    func addStay(firstNight: TripDay, nights: Int, coordinate: Coordinate, placeID: String? = nil, name: String? = nil) -> String {
        let naming = naming()
        let place = placeID.flatMap { naming?.catalog.place(id: $0) }
        let record = TripStayRecord(
            id: UUID().uuidString, firstDay: firstNight, nights: max(1, nights),
            coordinate: place?.coordinate ?? coordinate, placeID: place?.id, placeIsUserSet: place != nil,
            name: Self.cleaned(name), isManual: true
        )
        archive.insert(record, autoName: place?.name ?? naming?.match(record.coordinate).name, now: now())
        rebuild()
        return record.id
    }

    // MARK: Snapshot

    private func rebuild() {
        let stored = archive.stays()
        let naming = naming()
        if let naming { name(stored, with: naming) }
        let records = stored.map(\.record)
        let byID = Dictionary(stored.map { ($0.stayID, $0) }, uniquingKeysWith: { first, _ in first })
        let entries = TripLedger.compose(records, homeDays: analysis.homeDays, tonight: analysis.tonight)
        let rules = archive.rules

        let built = entries.map { entry in
            let stay = byID[entry.id]
            return Stay(
                id: entry.id, nightNumbers: entry.nightNumbers, nights: entry.nights, firstNight: entry.firstDay,
                arrival: entry.arrival ?? rules.window(entry.firstDay).start, coordinate: entry.coordinate,
                name: stay?.name ?? stay?.autoName ?? "", isNamedByUser: stay?.name != nil, placeID: stay?.placeID,
                placeIsUserSet: stay?.placeIsUserSet ?? false, note: stay?.note, isManual: entry.isManual,
                isTonight: entry.isTonight, unrecordedNightsBefore: entry.unrecordedNightsBefore
            )
        }
        stays = built.reversed()
        hiddenStays = stored.filter { $0.isHidden && $0.deletedAt == nil }.map {
            HiddenStay(
                id: $0.stayID, firstNight: TripDay(index: $0.firstDay), nights: $0.nights,
                coordinate: Coordinate(lat: $0.latitude, lon: $0.longitude), name: $0.name ?? $0.autoName ?? ""
            )
        }
        nightCount = entries.reduce(0) { $0 + $1.nights }
        tonight = stays.first { $0.isTonight }
        let homes = archive.homes()
        trail = TripLedger.trail(entries, stops: analysis.stops, homes: homes, rules: rules)
        distanceText = Self.atLeastText(zip(trail, trail.dropFirst()).reduce(0) { $0 + Geo.distance($1.0, $1.1) })
        if let naming {
            var visited = Set(built.compactMap(\.placeID))
            for stop in analysis.stops where !homes.contains(where: { Geo.distance($0, stop.coordinate) <= rules.homeMeters }) {
                visited.formUnion(naming.visitedPlaces(near: stop.coordinate))
            }
            visitedPlaceIDs = visited
        }
    }

    /// Fills in the automatic place and name of each stay he has not named or placed himself.
    private func name(_ stays: [TripStay], with naming: TripNaming) {
        var changed: [(TripStay, String?, String?)] = []
        for stay in stays where stay.deletedAt == nil {
            if stay.placeIsUserSet {
                if stay.autoName == nil, let id = stay.placeID { changed.append((stay, id, naming.catalog.place(id: id)?.name)) }
                continue
            }
            let match = naming.match(Coordinate(lat: stay.latitude, lon: stay.longitude))
            if match.placeID != stay.placeID || match.name != stay.autoName { changed.append((stay, match.placeID, match.name)) }
        }
        for (stay, placeID, name) in changed {
            archive.edit(stay.stayID, now: now()) {
                $0.placeID = placeID
                $0.autoName = name
            }
        }
    }

    /// Naming needs the dataset, so it waits until it has loaded (never in a background wake).
    private func naming() -> TripNaming? {
        if let namingOverride { return namingOverride }
        // Tests build a log with no recorder and never reach for the app's dataset.
        guard recorder != nil else { return nil }
        let model = AppModel.shared
        guard model.dataState == .ready else { return nil }
        let pins = UserStore.shared.pins().compactMap { pin -> TripNaming.Pin? in
            guard let coordinate = pin.coordinate, pin.accuracy == .exact, !pin.name.isEmpty else { return nil }
            return TripNaming.Pin(coordinate: coordinate, name: pin.name)
        }
        return TripNaming(catalog: model.catalog, gazetteer: model.gazetteer, pins: pins)
    }

    /// For tests: names from a fixed dataset.
    @ObservationIgnored var namingOverride: TripNaming?

    private func watchDataset() {
        withObservationTracking {
            _ = AppModel.shared.dataState
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.datasetChanged()
                self.watchDataset()
            }
        }
        datasetChanged()
    }

    private func datasetChanged() {
        guard AppModel.shared.dataState == .ready, !namedWithDataset else { return }
        namedWithDataset = true
        #if DEBUG
        if LaunchOptions.current.seedTrip {
            TripSeed.write(into: archive, catalog: AppModel.shared.catalog, now: now())
            recompute()
            return
        }
        #endif
        rebuild()
    }

    @objc private func didBecomeActive() {
        recompute()
    }

    /// "at least 1,240 km" for a straight-line distance, rounded down to the km under 20 km,
    /// to 5 km under 200, to 10 km under 2,000 and to 50 km beyond. Nil under 1 km.
    static func atLeastText(_ meters: Double) -> String? {
        guard meters.isFinite, meters >= 1000 else { return nil }
        let km = meters / 1000
        let step: Double = km < 20 ? 1 : km < 200 ? 5 : km < 2000 ? 10 : 50
        let floored = Int((km / step).rounded(.down) * step)
        return "at least \(floored.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_NZ")))) km"
    }

    private static func cleaned(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty ?? true) ? nil : trimmed
    }
}

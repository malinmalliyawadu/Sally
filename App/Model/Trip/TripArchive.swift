import Foundation
import SallyCore
import SwiftData

/// A visit as CoreLocation reported it, before it is stored.
nonisolated struct TripVisitReport: Hashable, Sendable {
    var coordinate: Coordinate
    var accuracy: Double
    /// Nil when the system could not say (it reports `distantPast`).
    var arrival: Date?
    /// Nil while he is still there (the system reports `distantFuture`).
    var departure: Date?
}

/// The trip log's storage: visits in, stays out. Small and synchronous so a background wake
/// stores a visit and recomputes in a few milliseconds.
///
/// Debug seeding is kept apart: records written by `-sallySeedTrip` carry `isSeed`, and while
/// any exist (or the flag is on) the archive reads and recomputes only those, leaving real
/// records untouched. `-sallyClearTrip` removes them and real data shows again.
final class TripArchive {
    let context: ModelContext
    let rules: TripRules
    /// Reading and recomputing seeded records instead of real ones.
    private(set) var seedMode: Bool

    init(container: ModelContainer, rules: TripRules = .standard, seedMode: Bool? = nil) {
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.rules = rules
        self.seedMode = false
        self.seedMode = seedMode ?? (LaunchOptions.current.seedTrip || hasSeed())
    }

    // MARK: Visits

    /// Stores a visit. The system reports most visits twice (on arrival, then with the
    /// departure), and sometimes repeats one: a report with the same arrival at the same
    /// place updates the stored visit instead of adding another.
    func record(_ report: TripVisitReport, receivedAt: Date, isSeed: Bool = false) {
        if let existing = matchingVisit(report, isSeed: isSeed) {
            existing.departure = report.departure ?? existing.departure
            existing.coordinate = report.coordinate
            existing.horizontalAccuracy = report.accuracy
            existing.receivedAt = receivedAt
        } else {
            context.insert(TripVisit(
                coordinate: report.coordinate, horizontalAccuracy: report.accuracy, arrival: report.arrival,
                departure: report.departure, receivedAt: receivedAt, isSeed: isSeed
            ))
        }
        save()
    }

    private func matchingVisit(_ report: TripVisitReport, isSeed: Bool) -> TripVisit? {
        guard let arrival = report.arrival else { return nil }
        // A stored visit was received after it began, so only recent receipts can match.
        let from = arrival.addingTimeInterval(-60)
        let descriptor = FetchDescriptor<TripVisit>(predicate: #Predicate { visit in
            visit.isSeed == isSeed && visit.receivedAt >= from
        })
        return ((try? context.fetch(descriptor)) ?? []).first { visit in
            guard let stored = visit.arrival else { return false }
            return abs(stored.timeIntervalSince(arrival)) <= 60
                && Geo.distance(visit.coordinate, report.coordinate) <= rules.matchMeters
        }
    }

    /// Visits in the current mode, oldest first.
    func visits() -> [TripVisit] {
        let seed = seedMode
        let descriptor = FetchDescriptor<TripVisit>(
            predicate: #Predicate { $0.isSeed == seed }, sortBy: [SortDescriptor(\.receivedAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Ends any visit still open at `date`: recording stopped, so nothing after it is known.
    func closeOpenVisits(at date: Date) {
        for visit in visits() where visit.departure == nil {
            visit.departure = max(date, visit.arrival ?? date)
        }
        save()
    }

    // MARK: Stays

    /// Stays in the current mode, deleted ones included.
    func stays() -> [TripStay] {
        let seed = seedMode
        let descriptor = FetchDescriptor<TripStay>(
            predicate: #Predicate { $0.isSeed == seed }, sortBy: [SortDescriptor(\.firstDay)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func stay(_ id: String) -> TripStay? {
        var descriptor = FetchDescriptor<TripStay>(predicate: #Predicate { $0.stayID == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Works the nights out from the stored visits and brings the stored stays in line,
    /// keeping everything Malin edited (see `TripLedger.reconcile`). Returns the analysis
    /// for the log.
    @discardableResult
    func recompute(now: Date, recordingEnded: Date?) -> TripAnalysis {
        let homes = homes()
        let analysis = TripNights.analyse(
            visits().map(\.sample), now: now, recordingEnded: recordingEnded, homes: homes, rules: rules
        )
        let stored = stays()
        let change = TripLedger.reconcile(computed: analysis.stays, stored: stored.map(\.record), rules: rules)
        guard !change.isEmpty else { return analysis }
        let byID = Dictionary(stored.map { ($0.stayID, $0) }, uniquingKeysWith: { first, _ in first })
        for update in change.updates { byID[update.id]?.apply(update, now: now) }
        for id in change.deletions { if let stay = byID[id] { context.delete(stay) } }
        for insert in change.inserts { context.insert(TripStay(insert, isSeed: seedMode, now: now)) }
        save()
        return analysis
    }

    /// Changes one stay and saves.
    func edit(_ id: String, now: Date, _ change: (TripStay) -> Void) {
        guard let stay = stay(id) else { return }
        change(stay)
        stay.updatedAt = now
        save()
    }

    func insert(_ record: TripStayRecord, autoName: String?, now: Date) {
        let stay = TripStay(record, isSeed: seedMode, now: now)
        stay.autoName = autoName
        context.insert(stay)
        save()
    }

    func delete(_ stay: TripStay) {
        context.delete(stay)
        save()
    }

    // MARK: Home

    /// Home, from Malin's labelled places in Google Maps: nights there are not trip nights.
    func homes() -> [Coordinate] {
        let descriptor = FetchDescriptor<SavedPin>(predicate: #Predicate { $0.name == "Home" })
        return ((try? context.fetch(descriptor)) ?? [])
            .filter { $0.source == .googleLabeled && $0.accuracy == .exact }
            .compactMap(\.coordinate)
    }

    // MARK: Erasing

    /// Deletes every real visit and stay. Seeded records are left to `-sallyClearTrip`.
    func eraseReal() {
        try? context.delete(model: TripVisit.self, where: #Predicate { !$0.isSeed })
        try? context.delete(model: TripStay.self, where: #Predicate { !$0.isSeed })
        save()
    }

    /// Deletes every seeded visit and stay and goes back to real data.
    func eraseSeed() {
        try? context.delete(model: TripVisit.self, where: #Predicate { $0.isSeed })
        try? context.delete(model: TripStay.self, where: #Predicate { $0.isSeed })
        save()
        seedMode = false
    }

    func hasSeed() -> Bool {
        var descriptor = FetchDescriptor<TripVisit>(predicate: #Predicate { $0.isSeed })
        descriptor.fetchLimit = 1
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    /// Starts reading seeded records. For `-sallySeedTrip`.
    func enterSeedMode() {
        seedMode = true
    }

    private func save() {
        try? context.save()
    }
}

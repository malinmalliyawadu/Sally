import Foundation

// MARK: - Stored stays

/// A stay as stored: the computed facts (days, where) plus everything Malin decided about it.
/// Value form of the app's `TripStay` model, so the rules below are pure and tested here.
public struct TripStayRecord: Hashable, Sendable {
    public var id: String
    public var firstDay: TripDay
    public var nights: Int
    public var coordinate: Coordinate
    public var arrival: Date?
    /// The place in the dataset it is at. Matched automatically unless `placeIsUserSet`.
    public var placeID: String?
    /// Malin chose the place (and so the coordinate). Recomputing never moves it.
    public var placeIsUserSet: Bool
    /// The name Malin gave it. Nil means the automatic name.
    public var name: String?
    public var note: String?
    public var isHidden: Bool
    /// Added by hand, not from visits. Never changed or removed by recomputing.
    public var isManual: Bool
    /// Deleted. Kept as a marker so the stay never comes back.
    public var isDeleted: Bool

    public init(
        id: String, firstDay: TripDay, nights: Int, coordinate: Coordinate, arrival: Date? = nil,
        placeID: String? = nil, placeIsUserSet: Bool = false, name: String? = nil, note: String? = nil,
        isHidden: Bool = false, isManual: Bool = false, isDeleted: Bool = false
    ) {
        self.id = id
        self.firstDay = firstDay
        self.nights = nights
        self.coordinate = coordinate
        self.arrival = arrival
        self.placeID = placeID
        self.placeIsUserSet = placeIsUserSet
        self.name = name
        self.note = note
        self.isHidden = isHidden
        self.isManual = isManual
        self.isDeleted = isDeleted
    }

    public var lastDay: TripDay { firstDay.adding(max(1, nights) - 1) }

    /// Malin changed something about it, so it is his and is never dropped silently.
    public var isEdited: Bool { name != nil || note != nil || placeIsUserSet || isHidden || isDeleted || isManual }

    /// Counted and shown.
    public var isVisible: Bool { !isHidden && !isDeleted }

    func overlap(_ first: TripDay, _ last: TripDay) -> Int {
        max(0, min(lastDay, last) - max(firstDay, first) + 1)
    }
}

/// What to do to the stored stays after recomputing.
public struct TripReconciliation: Hashable, Sendable {
    /// Stored stays whose facts changed (or that absorbed another), with their new values.
    public var updates: [TripStayRecord] = []
    /// New stays.
    public var inserts: [TripStayRecord] = []
    /// Ids of stored stays to remove.
    public var deletions: [String] = []

    public init() {}

    public var isEmpty: Bool { updates.isEmpty && inserts.isEmpty && deletions.isEmpty }
}

public enum TripLedger {
    /// Brings the stored automatic stays in line with freshly computed ones without ever
    /// undoing what Malin did.
    ///
    /// - A computed stay matches the stored automatic stays whose nights overlap it within
    ///   `matchMeters`. The best match (edited first, then most nights shared, then nearest)
    ///   takes the new days and arrival, and the new coordinate unless Malin set the place.
    ///   Its name, note, place and hidden flag are his and stay as they are.
    /// - A stay whose place Malin chose no longer stands where the phone was, so it also
    ///   matches, at any distance, the computed stay that shares the most nights with it.
    /// - Other stored stays it overlaps (two short stays that turned out to be one) fold into
    ///   it: their name, note and place fill whatever the kept one lacks, hidden carries
    ///   over, and then they are removed. If any of them was deleted and the kept one has no
    ///   edits of its own, the merged stay stays deleted.
    /// - A deleted stay that matches stays deleted: it does not come back.
    /// - A computed stay with no match is inserted.
    /// - A stored automatic stay that no longer matches anything is removed if it has no
    ///   edits, and kept if it has (his note is never thrown away).
    /// - Manual stays are never touched.
    public static func reconcile(
        computed: [TripComputedStay], stored: [TripStayRecord], rules: TripRules = .standard,
        makeID: () -> String = { UUID().uuidString }
    ) -> TripReconciliation {
        var result = TripReconciliation()
        var pool = stored.filter { !$0.isManual }
        var touched: Set<String> = []

        /// Where the nights of each stay with a chosen place went, by index in `computed`.
        var chosenMatch: [String: Int] = [:]
        for record in pool where record.placeIsUserSet {
            var best: (index: Int, nights: Int, meters: Double)?
            for (index, stay) in computed.enumerated() {
                let nights = record.overlap(stay.firstDay, stay.lastDay)
                guard nights > 0 else { continue }
                let meters = Geo.distance(record.coordinate, stay.coordinate)
                if let best, (best.nights, -best.meters) >= (nights, -meters) { continue }
                best = (index, nights, meters)
            }
            chosenMatch[record.id] = best?.index
        }

        for (index, stay) in computed.enumerated() {
            let overlapping = pool.enumerated().filter { _, record in
                record.overlap(stay.firstDay, stay.lastDay) > 0
                    && (chosenMatch[record.id] == index
                        || Geo.distance(record.coordinate, stay.coordinate) <= rules.matchMeters)
            }
            guard !overlapping.isEmpty else {
                result.inserts.append(TripStayRecord(
                    id: makeID(), firstDay: stay.firstDay, nights: stay.nights, coordinate: stay.coordinate, arrival: stay.arrival
                ))
                continue
            }
            let ranked = overlapping.map(\.element).sorted { a, b in
                let ae = a.isEdited && !a.isDeleted, be = b.isEdited && !b.isDeleted
                if ae != be { return ae }
                let ao = a.overlap(stay.firstDay, stay.lastDay), bo = b.overlap(stay.firstDay, stay.lastDay)
                if ao != bo { return ao > bo }
                return Geo.distance(a.coordinate, stay.coordinate) < Geo.distance(b.coordinate, stay.coordinate)
            }
            let original = ranked[0]
            var kept = original
            let keptHadEdits = original.isEdited && !original.isDeleted
            for other in ranked.dropFirst() {
                if kept.name == nil { kept.name = other.name }
                if kept.note == nil { kept.note = other.note }
                if !kept.placeIsUserSet, other.placeIsUserSet {
                    kept.placeID = other.placeID
                    kept.placeIsUserSet = true
                    kept.coordinate = other.coordinate
                }
                kept.isHidden = kept.isHidden || other.isHidden
                if other.isDeleted, !keptHadEdits { kept.isDeleted = true }
                result.deletions.append(other.id)
            }
            kept.firstDay = stay.firstDay
            kept.nights = stay.nights
            kept.arrival = stay.arrival
            if !kept.placeIsUserSet { kept.coordinate = stay.coordinate }
            if kept != original { result.updates.append(kept) }
            let used = Set(ranked.map(\.id))
            touched.formUnion(used)
            pool.removeAll { used.contains($0.id) }
        }

        for record in pool where !touched.contains(record.id) && !record.isEdited {
            result.deletions.append(record.id)
        }
        return result
    }

    /// Applies a reconciliation to a list of records, for tests and previews.
    public static func applying(_ change: TripReconciliation, to records: [TripStayRecord]) -> [TripStayRecord] {
        let updates = Dictionary(change.updates.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let deleted = Set(change.deletions)
        return records.filter { !deleted.contains($0.id) }.map { updates[$0.id] ?? $0 } + change.inserts
    }

    // MARK: The log

    /// A stay as the trip log shows it.
    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: String
        public let firstDay: TripDay
        public let nights: Int
        /// "Night 41" or "Nights 41 to 43": counted nights, oldest first.
        public let nightNumbers: ClosedRange<Int>
        public let coordinate: Coordinate
        public let arrival: Date?
        public let isManual: Bool
        /// Its last night is tonight, still going.
        public let isTonight: Bool
        /// Nights before this one with no record (not at home, not hidden).
        public let unrecordedNightsBefore: Int

        public var lastDay: TripDay { firstDay.adding(nights - 1) }
    }

    /// The visible stays, oldest first, numbered.
    ///
    /// Hidden and deleted stays are left out and not counted. A manual stay wins over the
    /// automatic stays on the nights it covers: they are cut back to the nights outside it
    /// and dropped if nothing is left. Nights at home, hidden nights and deleted nights are
    /// known, so they never show as unrecorded.
    public static func compose(_ records: [TripStayRecord], homeDays: Set<TripDay> = [], tonight: TripDay? = nil) -> [Entry] {
        let visible = records.filter(\.isVisible)
        let manualDays = Set(visible.filter(\.isManual).flatMap { $0.days })
        var spans: [(record: TripStayRecord, first: TripDay, nights: Int)] = []
        for record in visible {
            guard record.nights > 0 else { continue }
            if record.isManual {
                spans.append((record, record.firstDay, record.nights))
                continue
            }
            // Cut around manual stays: keep the longest run of nights they do not cover.
            var runs: [(TripDay, Int)] = []
            for day in record.days where !manualDays.contains(day) {
                if let last = runs.last, last.0.adding(last.1) == day {
                    runs[runs.count - 1].1 += 1
                } else {
                    runs.append((day, 1))
                }
            }
            if let run = runs.max(by: { $0.1 < $1.1 }) { spans.append((record, run.0, run.1)) }
        }
        spans.sort { $0.first == $1.first ? $0.record.id < $1.record.id : $0.first < $1.first }

        let known = homeDays.union(records.filter { !$0.isVisible }.flatMap { $0.days })
        var entries: [Entry] = []
        var counted = 0
        var previousLast: TripDay?
        for span in spans {
            var unrecorded = 0
            if let previousLast, span.first.index > previousLast.index + 1 {
                for index in (previousLast.index + 1)..<span.first.index where !known.contains(TripDay(index: index)) {
                    unrecorded += 1
                }
            }
            let last = span.first.adding(span.nights - 1)
            entries.append(Entry(
                id: span.record.id, firstDay: span.first, nights: span.nights,
                nightNumbers: (counted + 1)...(counted + span.nights), coordinate: span.record.coordinate,
                arrival: span.first == span.record.firstDay ? span.record.arrival : nil,
                isManual: span.record.isManual, isTonight: tonight != nil && last == tonight,
                unrecordedNightsBefore: unrecorded
            ))
            counted += span.nights
            previousLast = max(previousLast ?? last, last)
        }
        return entries
    }

    // MARK: Trail and distance

    /// The trail: stays in order, with the daytime stops between them, as points. Stops at
    /// home are left out, and a point closer than `trailMergeMeters` to the one before is
    /// dropped. Stays sort by arrival, or 9 pm on their first night when added by hand.
    public static func trail(
        _ entries: [Entry], stops: [TripStop], homes: [Coordinate] = [], rules: TripRules = .standard
    ) -> [Coordinate] {
        var points: [(Date, Coordinate)] = entries.map { entry in
            (entry.arrival ?? rules.window(entry.firstDay).start, entry.coordinate)
        }
        for stop in stops where !stop.isPartOfNight
            && !homes.contains(where: { Geo.distance($0, stop.coordinate) <= rules.homeMeters }) {
            points.append((stop.arrival, stop.coordinate))
        }
        points.sort { $0.0 < $1.0 }
        var trail: [Coordinate] = []
        for (_, point) in points {
            if let last = trail.last, Geo.distance(last, point) < rules.trailMergeMeters { continue }
            trail.append(point)
        }
        return trail
    }

    /// Road distance along the trail, estimated: straight lines times `roadFactor`.
    public static func distanceMeters(_ trail: [Coordinate], rules: TripRules = .standard) -> Double {
        zip(trail, trail.dropFirst()).reduce(0) { $0 + Geo.distance($1.0, $1.1) } * rules.roadFactor
    }

    /// "about 1,240 km". Nil under 1 km, when there is nothing to say yet. Rounded so the
    /// figure never looks more exact than it is: to the km under 20 km, to 5 km under 200,
    /// to 10 km under 2,000 and to 50 km beyond.
    public static func distanceText(_ meters: Double) -> String? {
        guard meters.isFinite, meters >= 1000 else { return nil }
        let km = meters / 1000
        let step: Double = km < 20 ? 1 : km < 200 ? 5 : km < 2000 ? 10 : 50
        let rounded = Int((km / step).rounded() * step)
        return "about \(grouped(rounded)) km"
    }

    static func grouped(_ value: Int) -> String {
        let digits = String(value)
        var out = ""
        for (offset, character) in digits.enumerated() {
            if offset > 0, (digits.count - offset) % 3 == 0 { out.append(",") }
            out.append(character)
        }
        return out
    }

    /// "Night 41" or "Nights 41 to 43".
    public static func nightsLabel(_ numbers: ClosedRange<Int>) -> String {
        numbers.count == 1 ? "Night \(numbers.lowerBound)" : "Nights \(numbers.lowerBound) to \(numbers.upperBound)"
    }
}

extension TripStayRecord {
    var days: [TripDay] { (0..<max(0, nights)).map { firstDay.adding($0) } }
}

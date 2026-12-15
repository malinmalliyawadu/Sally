import Foundation

// MARK: - Trip nights

/// One visit as the phone reported it: somewhere the van stopped, from when to when.
///
/// `arrival` is nil when the stop began before recording did and the recorder could not
/// say when (it normally substitutes the moment recording started). `departure` is nil
/// while he is still there, or when the system never reported him leaving.
public struct TripVisitSample: Hashable, Sendable {
    public var id: String
    public var coordinate: Coordinate
    /// Horizontal accuracy in metres. Negative means the position is not valid.
    public var accuracy: Double
    public var arrival: Date?
    public var departure: Date?

    public init(id: String, coordinate: Coordinate, accuracy: Double, arrival: Date?, departure: Date?) {
        self.id = id
        self.coordinate = coordinate
        self.accuracy = accuracy
        self.arrival = arrival
        self.departure = departure
    }
}

/// The rules that turn visits into nights and stays. Every number is here, so the rules can
/// be read in one place and tested as a whole.
///
/// **A night.** The night of day D is the window from 9 pm on D to 7 am on D + 1, New
/// Zealand time, with daylight saving: so the window is 10 hours most nights, 9 hours on
/// the night the clocks go forward (last Sunday of September) and 11 hours on the night
/// they go back (first Sunday of April). A night is counted at a place when he was there
/// for at least 4 hours of that window. Arriving at 2 am and staying past 7 am counts (5
/// hours). Arriving at 9 pm and leaving at 5 am counts (8 hours). Arriving at 2 am and
/// leaving at 5 am does not (3 hours). Each night has at most one place: the one with the
/// most time in the window.
///
/// **One place.** Visits are the same place when they are within `samePlaceMeters` of each
/// other, widened by their accuracy up to `samePlaceMaximumMeters`. Two visits at the same
/// place less than `gapFillSeconds` apart count the gap as time there, so a stop split in
/// two by a flaky fix is still one stop. Overlapping visits at one place count their time
/// once.
///
/// **What is ignored.** Visits less accurate than `maximumAccuracy` metres (or invalid), and
/// visits out on Cook Strait (`TripWater`): a night on the moving ferry is not a stay.
///
/// **Missing departures.** A visit with no departure that is the latest one is still going:
/// it runs until now (or until recording was turned off). An older visit with no departure
/// runs until the next visit began, if that was within `missingDepartureTrustSeconds`;
/// otherwise only its arrival is known and it covers no time. Days with no visits are a gap
/// and are never filled in.
///
/// **Tonight.** While the latest visit is still going, after `eveningStartHour` and before
/// the window closes, tonight counts as in progress when staying until 7 am would make the
/// 4 hours. It drops out again if he moves on.
///
/// **Stays.** Nights on consecutive days within `sameStayMeters` of the stay's first night are
/// one stay ("Nights 41 to 43"). A day with no night breaks a stay.
///
/// **Home.** Nights within `homeMeters` of home are not trip nights. They are left out of the
/// count and are not shown as missing.
///
/// **Stops.** Any visit of `minimumStopSeconds` (20 minutes) or more is a stop: the places
/// worth seeing near it count as visited. Stops that are not part of a night are the
/// daytime stops on the trail.
///
/// **Distance.** Straight lines between the points of the trail, times `roadFactor`, and
/// always worded "about".
public struct TripRules: Sendable {
    public var calendar: Calendar
    public var nightStartHour = 21
    public var nightEndHour = 7
    public var minimumNightSeconds: TimeInterval = 4 * 3600
    public var eveningStartHour = 18
    public var samePlaceMeters: Double = 250
    public var samePlaceMaximumMeters: Double = 500
    public var gapFillSeconds: TimeInterval = 3600
    public var maximumAccuracy: Double = 1000
    public var missingDepartureTrustSeconds: TimeInterval = 26 * 3600
    public var sameStayMeters: Double = 400
    public var homeMeters: Double = 300
    public var minimumStopSeconds: TimeInterval = 20 * 60
    /// Trail points closer than this to the previous one are dropped.
    public var trailMergeMeters: Double = 500
    public var roadFactor = 1.3
    /// How far a stored stay may be from a recomputed one and still be the same stay.
    public var matchMeters: Double = 500

    public init(calendar: Calendar = .newZealand) {
        self.calendar = calendar
    }

    public static let standard = TripRules()

    /// The window of the night of `day`.
    public func window(_ day: TripDay) -> (start: Date, end: Date) {
        (day.date(hour: nightStartHour, calendar: calendar), day.adding(1).date(hour: nightEndHour, calendar: calendar))
    }

    /// The night an instant belongs to: before 7 am it is the previous day's night.
    public func night(containing date: Date) -> TripDay {
        let day = TripDay(containing: date, calendar: calendar)
        let hour = calendar.component(.hour, from: date)
        return hour < nightEndHour ? day.adding(-1) : day
    }
}

/// One night counted at one place.
public struct TripNight: Hashable, Sendable {
    public let day: TripDay
    public let coordinate: Coordinate
    /// Seconds at the place inside the night window (projected to 7 am while in progress).
    public let seconds: TimeInterval
    /// Tonight, still going.
    public let isInProgress: Bool
    /// When he got to the place, the earliest arrival among the visits that make the night.
    public let arrival: Date
    public let isHome: Bool
    public let visitIDs: [String]
}

/// Consecutive nights at one place.
public struct TripComputedStay: Hashable, Sendable {
    public let firstDay: TripDay
    public let nights: Int
    public let coordinate: Coordinate
    public let arrival: Date
    /// The last night is tonight, still going.
    public let isInProgress: Bool
    public let visitIDs: [String]

    public var lastDay: TripDay { firstDay.adding(nights - 1) }

    public init(firstDay: TripDay, nights: Int, coordinate: Coordinate, arrival: Date, isInProgress: Bool = false, visitIDs: [String] = []) {
        self.firstDay = firstDay
        self.nights = nights
        self.coordinate = coordinate
        self.arrival = arrival
        self.isInProgress = isInProgress
        self.visitIDs = visitIDs
    }
}

/// A visit of 20 minutes or more.
public struct TripStop: Hashable, Sendable {
    public let visitID: String
    public let coordinate: Coordinate
    public let arrival: Date
    public let departure: Date
    /// Part of a counted night (or a night at home).
    public let isPartOfNight: Bool

    public init(visitID: String, coordinate: Coordinate, arrival: Date, departure: Date, isPartOfNight: Bool) {
        self.visitID = visitID
        self.coordinate = coordinate
        self.arrival = arrival
        self.departure = departure
        self.isPartOfNight = isPartOfNight
    }
}

/// Everything worked out from the visits.
public struct TripAnalysis: Sendable {
    public var nights: [TripNight] = []
    /// Stays away from home, oldest first.
    public var stays: [TripComputedStay] = []
    /// Nights spent at home: known, not counted, not missing.
    public var homeDays: Set<TripDay> = []
    /// Every stop, oldest first.
    public var stops: [TripStop] = []
    /// The night in progress, if tonight counts so far.
    public var tonight: TripDay?

    public init() {}
}

public enum TripNights {
    /// A visit as a span of time, after the cleaning rules.
    struct Span {
        let id: String
        let coordinate: Coordinate
        let accuracy: Double
        let start: Date
        let end: Date
        /// The latest visit, still going.
        let isOpen: Bool
    }

    /// Works out nights, stays and stops.
    ///
    /// - Parameters:
    ///   - now: the current time. Nothing is counted after it.
    ///   - recordingEnded: when recording was turned off, if it is off. An unfinished visit
    ///     ends there instead of now, and no night is in progress.
    ///   - homes: home (and any other place whose nights are not trip nights).
    public static func analyse(
        _ visits: [TripVisitSample], now: Date, recordingEnded: Date? = nil, homes: [Coordinate] = [],
        rules: TripRules = .standard
    ) -> TripAnalysis {
        let spans = spans(from: visits, now: now, recordingEnded: recordingEnded, rules: rules)
        var analysis = TripAnalysis()
        analysis.nights = nights(from: spans, now: now, stillRecording: recordingEnded == nil, homes: homes, rules: rules)
        analysis.homeDays = Set(analysis.nights.filter(\.isHome).map(\.day))
        analysis.stays = stays(from: analysis.nights.filter { !$0.isHome }, rules: rules)
        analysis.tonight = analysis.nights.last(where: \.isInProgress).flatMap { $0.isHome ? nil : $0.day }
        let nightVisits = Set(analysis.nights.flatMap(\.visitIDs))
        analysis.stops = spans
            .filter { $0.end.timeIntervalSince($0.start) >= rules.minimumStopSeconds }
            .map { TripStop(visitID: $0.id, coordinate: $0.coordinate, arrival: $0.start, departure: $0.end, isPartOfNight: nightVisits.contains($0.id)) }
        return analysis
    }

    // MARK: Cleaning

    static func spans(from visits: [TripVisitSample], now: Date, recordingEnded: Date?, rules: TripRules) -> [Span] {
        let usable = visits.compactMap { visit -> (TripVisitSample, Date)? in
            guard visit.accuracy >= 0, visit.accuracy <= rules.maximumAccuracy,
                  !TripWater.isOnCookStrait(visit.coordinate),
                  let start = visit.arrival ?? visit.departure, start <= now
            else { return nil }
            return (visit, start)
        }
        .sorted { $0.1 == $1.1 ? $0.0.id < $1.0.id : $0.1 < $1.1 }

        let openEnd = min(recordingEnded ?? now, now)
        var spans: [Span] = []
        for (offset, (visit, start)) in usable.enumerated() {
            var end: Date
            var isOpen = false
            if let departure = visit.departure {
                end = min(departure, now)
            } else if offset == usable.count - 1 {
                end = max(start, openEnd)
                isOpen = recordingEnded == nil
            } else {
                let next = usable[offset + 1].1
                end = next.timeIntervalSince(start) <= rules.missingDepartureTrustSeconds ? next : start
            }
            if let recordingEnded, visit.departure == nil { end = min(end, max(start, recordingEnded)) }
            guard end >= start else { continue }
            spans.append(Span(id: visit.id, coordinate: visit.coordinate, accuracy: visit.accuracy, start: start, end: end, isOpen: isOpen))
        }
        return spans
    }

    // MARK: Nights

    struct Piece {
        let span: Span
        let start: Date
        let end: Date
        var seconds: TimeInterval { end.timeIntervalSince(start) }
    }

    static func nights(from spans: [Span], now: Date, stillRecording: Bool, homes: [Coordinate], rules: TripRules) -> [TripNight] {
        var pieces: [TripDay: [Piece]] = [:]
        var inProgressDays: Set<TripDay> = []
        let currentNight = rules.night(containing: now)
        for span in spans {
            let first = rules.night(containing: span.start)
            let last = rules.night(containing: span.end)
            guard first <= last else { continue }
            for index in first.index...last.index {
                let day = TripDay(index: index)
                let window = rules.window(day)
                var end = min(span.end, window.end)
                // Tonight, still there: count as if he stays until morning.
                if span.isOpen, stillRecording, day == currentNight, now < window.end,
                   now >= day.date(hour: rules.eveningStartHour, calendar: rules.calendar) {
                    end = window.end
                    inProgressDays.insert(day)
                }
                let start = max(span.start, window.start)
                if end > start { pieces[day, default: []].append(Piece(span: span, start: start, end: end)) }
            }
        }
        return pieces.keys.sorted().compactMap { day in
            guard let best = bestPlace(pieces[day] ?? [], rules: rules), best.seconds >= rules.minimumNightSeconds else { return nil }
            let isHome = homes.contains { Geo.distance($0, best.coordinate) <= rules.homeMeters }
            let inProgress = inProgressDays.contains(day) && best.pieces.contains { $0.span.isOpen }
            return TripNight(
                day: day, coordinate: best.coordinate, seconds: best.seconds, isInProgress: inProgress,
                arrival: best.pieces.map(\.span.start).min() ?? rules.window(day).start, isHome: isHome,
                visitIDs: best.pieces.map(\.span.id)
            )
        }
    }

    /// Groups one night's pieces by place and returns the place with the most time.
    static func bestPlace(_ pieces: [Piece], rules: TripRules) -> (coordinate: Coordinate, seconds: TimeInterval, pieces: [Piece])? {
        // Longest pieces anchor the groups, so a group sits where most of the time was.
        let ordered = pieces.sorted { $0.seconds == $1.seconds ? $0.start < $1.start : $0.seconds > $1.seconds }
        var groups: [(anchor: Span, pieces: [Piece])] = []
        for piece in ordered {
            if let index = groups.firstIndex(where: { samePlace($0.anchor, piece.span, rules: rules) }) {
                groups[index].pieces.append(piece)
            } else {
                groups.append((piece.span, [piece]))
            }
        }
        let scored = groups.map { group in (group, unionSeconds(group.pieces, gapFill: rules.gapFillSeconds)) }
        guard let best = scored.max(by: { $0.1 < $1.1 }) else { return nil }
        return (best.0.anchor.coordinate, best.1, best.0.pieces)
    }

    static func samePlace(_ a: Span, _ b: Span, rules: TripRules) -> Bool {
        let radius = min(rules.samePlaceMaximumMeters, max(rules.samePlaceMeters, a.accuracy + b.accuracy))
        return Geo.distance(a.coordinate, b.coordinate) <= radius
    }

    /// Total time covered by the pieces, counting overlaps once and short gaps as covered.
    static func unionSeconds(_ pieces: [Piece], gapFill: TimeInterval) -> TimeInterval {
        let sorted = pieces.sorted { $0.start < $1.start }
        guard var current = sorted.first.map({ ($0.start, $0.end) }) else { return 0 }
        var total: TimeInterval = 0
        for piece in sorted.dropFirst() {
            if piece.start.timeIntervalSince(current.1) <= gapFill {
                current.1 = max(current.1, piece.end)
            } else {
                total += current.1.timeIntervalSince(current.0)
                current = (piece.start, piece.end)
            }
        }
        return total + current.1.timeIntervalSince(current.0)
    }

    // MARK: Stays

    static func stays(from nights: [TripNight], rules: TripRules) -> [TripComputedStay] {
        var groups: [[TripNight]] = []
        for night in nights {
            if let first = groups.last?.first, let previous = groups.last?.last,
               night.day == previous.day.adding(1),
               Geo.distance(first.coordinate, night.coordinate) <= rules.sameStayMeters {
                groups[groups.count - 1].append(night)
            } else {
                groups.append([night])
            }
        }
        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            // The night with the most time at the place says where the van stood.
            let anchor = group.max { $0.seconds < $1.seconds } ?? first
            var ids: [String] = []
            for id in group.flatMap(\.visitIDs) where !ids.contains(id) { ids.append(id) }
            return TripComputedStay(
                firstDay: first.day, nights: group.count, coordinate: anchor.coordinate,
                arrival: first.arrival, isInProgress: last.isInProgress, visitIDs: ids
            )
        }
    }
}

// MARK: - Water

/// Open water where a visit cannot be a place to sleep.
public enum TripWater {
    /// Cook Strait between the Wellington coast and the Marlborough coast, drawn a few
    /// kilometres off both shores so no coastal campsite falls inside. The ferry crosses it;
    /// a visit reported out there is the ship, not a stay.
    static let cookStrait: [Coordinate] = [
        Coordinate(lat: -41.24, lon: 174.40),
        Coordinate(lat: -41.17, lon: 174.50),
        Coordinate(lat: -41.27, lon: 174.58),
        Coordinate(lat: -41.38, lon: 174.66),
        Coordinate(lat: -41.41, lon: 174.80),
        Coordinate(lat: -41.55, lon: 174.72),
        Coordinate(lat: -41.48, lon: 174.40),
    ]

    public static func isOnCookStrait(_ point: Coordinate) -> Bool {
        contains(cookStrait, point)
    }

    /// Even-odd point in polygon, fine at this scale.
    static func contains(_ polygon: [Coordinate], _ point: Coordinate) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.lat > point.lat) != (b.lat > point.lat),
               point.lon < (b.lon - a.lon) * (point.lat - a.lat) / (b.lat - a.lat) + a.lon {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}

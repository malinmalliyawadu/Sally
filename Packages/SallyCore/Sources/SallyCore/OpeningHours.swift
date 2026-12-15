import Foundation

// MARK: - Opening hours

public enum OpenStatus: Hashable, Sendable {
    case alwaysOpen
    /// Open now. `closesAt` is nil when the closing time cannot be worked out.
    case open(closesAt: Date?)
    /// Closed now. `opensAt` is nil when the next opening cannot be worked out.
    case closed(opensAt: Date?)
    case unknown

    public var isOpen: Bool? {
        switch self {
        case .alwaysOpen, .open: true
        case .closed: false
        case .unknown: nil
        }
    }

    /// True when open now and closing within `minutes` of `date`.
    public func closes(within minutes: Int, of date: Date) -> Bool {
        guard case .open(let closesAt?) = self else { return false }
        let left = closesAt.timeIntervalSince(date)
        return left >= 0 && left <= Double(minutes) * 60
    }

    /// True when closed now and opening within `minutes` of `date`.
    public func opens(within minutes: Int, of date: Date) -> Bool {
        guard case .closed(let opensAt?) = self else { return false }
        let wait = opensAt.timeIntervalSince(date)
        return wait >= 0 && wait <= Double(minutes) * 60
    }

    /// The coarse state a status plate shows, using `OpenStatus.closingSoonMinutes`.
    public func tone(at date: Date) -> StatusTone {
        switch self {
        case .alwaysOpen: .open
        case .open: closes(within: Self.closingSoonMinutes, of: date) ? .closingSoon : .open
        case .closed: .closed
        case .unknown: .unknown
        }
    }

    /// Within this many minutes of closing a place counts as "closes soon".
    public static let closingSoonMinutes = 60
}

/// What a status plate shows, independent of the exact times.
public enum StatusTone: String, Hashable, Sendable, CaseIterable {
    case open
    case closingSoon
    case closed
    case unknown
}

/// One day's opening spans in minutes from midnight, for showing a week of hours.
public struct DayHours: Hashable, Sendable {
    /// 1 = Monday ... 7 = Sunday.
    public let weekday: Int
    /// Empty means closed that day. A span may run past 1440 when it closes after midnight.
    /// The upper bound is the closing minute: 07:00-21:00 is `420...1260`.
    public let spans: [ClosedRange<Int>]
    /// The last span has no closing time ("08:00+"). Its upper bound is then 1440.
    public let openEnded: Bool
    /// The source gives this day's hours in a form Sally cannot work out (sunrise or sunset
    /// times, an explicit "unknown"). `spans` is empty.
    public let isUnknown: Bool

    public init(weekday: Int, spans: [ClosedRange<Int>]) {
        self.init(weekday: weekday, spans: spans, openEnded: false, isUnknown: false)
    }

    public init(weekday: Int, spans: [ClosedRange<Int>], openEnded: Bool, isUnknown: Bool) {
        self.weekday = weekday
        self.spans = spans
        self.openEnded = openEnded
        self.isUnknown = isUnknown
    }

    /// Open for the whole day, midnight to midnight.
    public var isAllDay: Bool {
        !isUnknown && !openEnded && spans.contains { $0.lowerBound <= 0 && $0.upperBound >= 1440 }
    }

    /// Known to be closed all day.
    public var isClosed: Bool { !isUnknown && spans.isEmpty }
}

/// Parsed OSM `opening_hours` value. Supports the subset NZ data actually uses:
/// "24/7", weekday ranges and lists, multiple time spans, "off"/"closed", "PH" rules
/// (ignored for status), spans past midnight, and ";"-separated rules where later rules
/// override earlier ones. See `OpeningHoursParser.swift` for the full list.
public struct OpeningHours: Hashable, Sendable {
    public let raw: String
    /// True for "24/7" and for anything equivalent with no exceptions, such as
    /// "Mo-Su 00:00-24:00".
    public let isAlwaysOpen: Bool
    /// Seven entries, Monday first. Nil when the string could not be parsed, and also when
    /// the hours change with the time of year ("Oct-Mar: 07:00-21:00; Apr-Sep: 07:00-19:00"),
    /// because no single week describes them; use `week(containing:calendar:)` for those.
    /// One-off dates such as "Dec 25 off" are left out of this week but count for `status`.
    public let week: [DayHours]?
    /// The string was understood, so `status` gives a real answer.
    public let isRecognized: Bool
    /// The hours depend on the date (seasons or one-off dates), not only on the weekday.
    public let variesByDate: Bool

    private let rules: [OHRule]?

    public init(_ raw: String) {
        self.raw = raw
        let parsed = OpeningHoursParser.parse(raw)
        // A string that only ever says "unknown" (or only uses sunrise and sunset) tells us
        // nothing.
        let rules = parsed.flatMap { rules in rules.contains { $0.modifier != .unknown } ? rules : nil }
        self.rules = rules
        isRecognized = rules != nil
        let dated = rules?.contains { $0.dates != nil } ?? false
        let seasonal = rules?.contains { rule in rule.dates?.contains { !$0.isShortException } ?? false } ?? false
        variesByDate = dated

        if let rules, !seasonal {
            let days = (1...7).map { weekday in Self.dayHours(rules.evaluate(weekday: weekday, month: nil, day: nil), weekday: weekday) }
            week = days
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            isAlwaysOpen = trimmed == "24/7" || (!dated && days.allSatisfy(\.isAllDay))
        } else {
            week = nil
            isAlwaysOpen = raw.trimmingCharacters(in: .whitespaces) == "24/7"
        }
    }

    public static func == (a: OpeningHours, b: OpeningHours) -> Bool { a.raw == b.raw }
    public func hash(into hasher: inout Hasher) { hasher.combine(raw) }

    /// The seven days (Monday first) of the week containing `date`, with seasons and one-off
    /// dates applied. Nil when the string could not be parsed.
    public func week(containing date: Date, calendar: Calendar = .newZealand) -> [DayHours]? {
        guard let rules else { return nil }
        let weekday = Self.isoWeekday(calendar.component(.weekday, from: date))
        guard let anchor = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return nil }
        return (1...7).map { wd in
            let day = calendar.date(byAdding: .day, value: wd - weekday, to: anchor) ?? anchor
            let c = calendar.dateComponents([.month, .day], from: day)
            return Self.dayHours(rules.evaluate(weekday: wd, month: c.month, day: c.day), weekday: wd)
        }
    }

    /// Hours for the local day containing `date`, with seasons and one-off dates applied.
    public func day(containing date: Date, calendar: Calendar = .newZealand) -> DayHours? {
        guard let rules else { return nil }
        let c = calendar.dateComponents([.weekday, .month, .day], from: date)
        let wd = Self.isoWeekday(c.weekday ?? 2)
        return Self.dayHours(rules.evaluate(weekday: wd, month: c.month, day: c.day), weekday: wd)
    }

    /// Status at a moment, in New Zealand time unless another calendar is passed.
    ///
    /// Closing and opening times are real instants in that calendar, so they are right across
    /// midnight, across days (the next opening may be days away, or months for a seasonal
    /// camp) and across daylight saving changes. Spans that run into each other across
    /// midnight count as one opening: a place open "Mo-Th 00:00-24:00; Fr 00:00-20:00" closes
    /// on Friday at 8 pm whatever day it is asked on.
    public func status(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        if isAlwaysOpen { return .alwaysOpen }
        guard let rules else { return .unknown }
        var timeline = Timeline(rules: rules, calendar: calendar, around: date)
        var inside = false
        var currentEnd = date
        while let item = timeline.next() {
            switch item {
            case .unknownDay(let start, let end):
                if inside {
                    if start <= currentEnd { return .open(closesAt: nil) }
                    return .open(closesAt: currentEnd)
                }
                if start <= date && date < end { return .unknown }
                if start > date { return .closed(opensAt: nil) }
            case .span(let start, let end, let openEnded):
                if inside {
                    guard start <= currentEnd else { return .open(closesAt: currentEnd) }
                    if openEnded { return .open(closesAt: nil) }
                    currentEnd = max(currentEnd, end)
                } else if start <= date && date < end {
                    if openEnded { return .open(closesAt: nil) }
                    inside = true
                    currentEnd = end
                } else if start > date {
                    return .closed(opensAt: start)
                }
            }
        }
        // Ran past the search horizon (more than a year ahead).
        return inside ? .open(closesAt: nil) : .closed(opensAt: nil)
    }

    /// True when open at `date` and closing within `minutes`.
    public func closesWithin(_ minutes: Int, of date: Date, calendar: Calendar = .newZealand) -> Bool {
        status(at: date, calendar: calendar).closes(within: minutes, of: date)
    }

    // MARK: Internals

    /// Calendar weekday (1 = Sunday) to ISO weekday (1 = Monday).
    static func isoWeekday(_ calendarWeekday: Int) -> Int { (calendarWeekday + 5) % 7 + 1 }

    private static func dayHours(_ day: OHDay, weekday: Int) -> DayHours {
        DayHours(
            weekday: weekday,
            spans: day.spans.map { $0.start...$0.end },
            openEnded: day.spans.last?.openEnded ?? false,
            isUnknown: day.unknown
        )
    }
}

/// Walks opening spans forward in time, day by day, as absolute instants. Spans come out in
/// order of their start.
private struct Timeline {
    enum Item {
        case span(start: Date, end: Date, openEnded: Bool)
        case unknownDay(start: Date, end: Date)
    }

    /// How far ahead to look for a closing or opening time.
    static let horizonDays = 400

    let rules: [OHRule]
    let calendar: Calendar
    /// Noon on the local day containing the asked moment: safe to add days to across
    /// daylight saving changes.
    let anchor: Date?
    var dayOffset = -1
    var pending: [Item] = []
    var pendingIndex = 0

    init(rules: [OHRule], calendar: Calendar, around date: Date) {
        self.rules = rules
        self.calendar = calendar
        anchor = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date)
    }

    mutating func next() -> Item? {
        while pendingIndex >= pending.count {
            guard dayOffset <= Self.horizonDays, let anchor else { return nil }
            pending = items(forDayOffset: dayOffset, anchor: anchor)
            pendingIndex = 0
            dayOffset += 1
        }
        defer { pendingIndex += 1 }
        return pending[pendingIndex]
    }

    private func items(forDayOffset offset: Int, anchor: Date) -> [Item] {
        guard let noon = calendar.date(byAdding: .day, value: offset, to: anchor) else { return [] }
        let c = calendar.dateComponents([.year, .month, .day, .weekday], from: noon)
        guard let year = c.year, let month = c.month, let day = c.day, let weekday = c.weekday else { return [] }
        let evaluated = rules.evaluate(weekday: OpeningHours.isoWeekday(weekday), month: month, day: day)
        if evaluated.unknown {
            guard let start = instant(year, month, day, minute: 0),
                  let end = instant(year, month, day, minute: 1440) else { return [] }
            return [.unknownDay(start: start, end: end)]
        }
        return evaluated.spans.compactMap { span in
            guard let start = instant(year, month, day, minute: span.start),
                  let end = instant(year, month, day, minute: span.end) else { return nil }
            return .span(start: start, end: end, openEnded: span.openEnded)
        }
    }

    /// The instant `minute` minutes of wall-clock time after the local midnight starting the
    /// given day. Minutes past 1440 fall on later days.
    private func instant(_ year: Int, _ month: Int, _ day: Int, minute: Int) -> Date? {
        var base = DateComponents()
        base.year = year
        base.month = month
        base.day = day
        base.hour = 12
        guard let noon = calendar.date(from: base) else { return nil }
        let dayShift = minute / 1440
        let m = minute % 1440
        guard let target = dayShift == 0 ? noon : calendar.date(byAdding: .day, value: dayShift, to: noon) else {
            return nil
        }
        // Wall-clock time on that day. A time in a daylight saving gap (02:00-03:00 on the last
        // Sunday of September in NZ) moves forward to the next valid one; a repeated time (the
        // hour before 03:00 on the first Sunday of April) takes its first occurrence.
        return calendar.date(
            bySettingHour: m / 60, minute: m % 60, second: 0, of: target,
            matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward
        )
    }
}

public extension Calendar {
    /// Gregorian calendar in Pacific/Auckland.
    static var newZealand: Calendar { nzCalendar }

    private static let nzCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Auckland") ?? .current
        calendar.firstWeekday = 2
        calendar.locale = Locale(identifier: "en_NZ")
        return calendar
    }()
}

public extension Place {
    /// Parsed `hours`, nil when there are none.
    var openingHours: OpeningHours? { hours.map(OpeningHours.init) }

    /// Status for the public. For gyms use `memberStatus` instead: members get in after hours.
    func openStatus(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        guard let hours else { return .unknown }
        return OpeningHours(hours).status(at: date, calendar: calendar)
    }

    /// Status for a member with after-hours access.
    func memberStatus(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        if let gym, gym.access24h { return .alwaysOpen }
        return openStatus(at: date, calendar: calendar)
    }

    /// The status Sally should show: member access for gyms and public hours for everything
    /// else, except that a camp is never open or closed by the clock: its daily hours are the
    /// office's and say nothing about staying the night. Shut for days on end, it is closed.
    func usableStatus(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        switch kind {
        case .gym: memberStatus(at: date, calendar: calendar)
        case .camp: seasonalStatus(at: date, calendar: calendar)
        default: openStatus(at: date, calendar: calendar)
        }
    }

    /// Closed when it does not open again within three days (a long weekend for an office),
    /// otherwise unknown.
    private func seasonalStatus(at date: Date, calendar: Calendar) -> OpenStatus {
        let status = openStatus(at: date, calendar: calendar)
        guard case .closed(let opensAt) = status else { return .unknown }
        if let opensAt, opensAt.timeIntervalSince(date) <= 3 * 86_400 { return .unknown }
        return status
    }
}

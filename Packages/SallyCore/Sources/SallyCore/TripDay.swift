import Foundation

/// A calendar day in New Zealand, counted in days since 1970-01-01. A night is named by the
/// day its evening falls on: the night of 15 December runs from 9 pm on the 15th to 7 am on
/// the 16th.
///
/// Plain day arithmetic, so "the next night" and "three nights later" never depend on clock
/// changes. Converting to and from instants takes a calendar (see `TripRules.calendar`).
public struct TripDay: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    /// Days since 1970-01-01 in the proleptic Gregorian calendar.
    public let index: Int

    public init(index: Int) {
        self.index = index
    }

    /// The day with this year, month and day.
    public init(year: Int, month: Int, day: Int) {
        // Days from civil, after Howard Hinnant's algorithm.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        index = era * 146_097 + doe - 719_468
    }

    /// The calendar day `date` falls on, in `calendar`'s time zone.
    public init(containing date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public var year: Int { civil.year }
    public var month: Int { civil.month }
    public var day: Int { civil.day }

    private var civil: (year: Int, month: Int, day: Int) {
        let z = index + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    public func adding(_ days: Int) -> TripDay { TripDay(index: index + days) }

    /// Whole days from `b` to `a`.
    public static func - (a: TripDay, b: TripDay) -> Int { a.index - b.index }

    public static func < (a: TripDay, b: TripDay) -> Bool { a.index < b.index }

    /// The instant at `hour`:`minute` on this day in `calendar`'s time zone. Hours that a clock
    /// change skips resolve to the next valid time.
    public func date(hour: Int, minute: Int = 0, calendar: Calendar) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: TimeInterval(index) * 86_400)
    }

    /// "2026-12-15".
    public var description: String {
        let c = civil
        return String(format: "%04d-%02d-%02d", c.year, c.month, c.day)
    }
}

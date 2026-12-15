import Foundation
import SallyCore

/// The words on the wall: how long a stay was and when, in plain NZ English.
enum TripText {
    /// "3 nights, 12 to 14 December", "1 night, 9 December", "2 nights so far, since 14
    /// December". The year joins in when it is not this year.
    static func nightsAndDates(_ stay: TripLog.Stay, now: Date) -> String {
        let nights = nightsWord(stay.nights)
        if stay.isTonight {
            return stay.nights == 1 ? "Tonight" : "\(nights) so far, since \(day(stay.firstNight, now: now))"
        }
        return "\(nights), \(span(first: stay.firstNight, nights: stay.nights, now: now))"
    }

    /// "12 to 14 December", "30 November to 2 December", "9 December".
    static func span(first: TripDay, nights: Int, now: Date) -> String {
        let last = first.adding(max(1, nights) - 1)
        guard last != first else { return day(first, now: now) }
        let showYear = last.year != thisYear(now)
        if first.year == last.year, first.month == last.month {
            return "\(first.day) to \(day(last, now: now))"
        }
        let start = first.year == last.year || !showYear ? dayMonth(first) : "\(dayMonth(first)) \(first.year)"
        return "\(start) to \(day(last, now: now))"
    }

    /// "12 December", or "12 December 2025" in another year.
    static func day(_ day: TripDay, now: Date) -> String {
        day.year == thisYear(now) ? dayMonth(day) : "\(dayMonth(day)) \(day.year)"
    }

    /// "1 night", "3 nights".
    static func nightsWord(_ count: Int) -> String {
        count == 1 ? "1 night" : "\(count.formatted()) nights"
    }

    /// The line where nights went unrecorded: "1 night not noted".
    static func unrecorded(_ count: Int) -> String {
        "\(nightsWord(count)) not noted"
    }

    private static func dayMonth(_ day: TripDay) -> String {
        "\(day.day) \(months[max(0, min(11, day.month - 1))])"
    }

    private static func thisYear(_ now: Date) -> Int {
        TripDay(containing: now, calendar: .newZealand).year
    }

    private static let months = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]
}

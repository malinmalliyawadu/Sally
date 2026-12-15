import Foundation

// MARK: - Formatting

/// Plain-words formatting for the phone and CarPlay UIs. NZ English, sentence case, 12-hour
/// times, km. Output never contains an em dash. Every function is pure: pass `now` and the
/// calendar explicitly when the result depends on them.
public enum Format {
    /// "850 m", "2.4 km", "11 km", "120 km". Metres round to 50, under 10 km keeps one decimal.
    public static func distance(_ meters: Double) -> String {
        let parts = distanceParts(meters)
        return "\(parts.value) \(parts.unit)"
    }

    /// The numeral and its unit separately, for sign-style layouts that set them at
    /// different sizes: ("2.4", "km"), ("850", "m").
    public static func distanceParts(_ meters: Double) -> (value: String, unit: String) {
        let m = meters.isFinite ? max(0, meters) : 0
        if m < 950 {
            return ("\(max(50, Int((m / 50).rounded()) * 50))", "m")
        }
        let km = m / 1000
        // Round first so 9.96 km reads "10 km", not "10.0 km".
        let tenths = (km * 10).rounded() / 10
        if tenths < 10 {
            let whole = Int(tenths)
            let decimal = Int((tenths * 10).rounded()) % 10
            return ("\(whole).\(decimal)", "km")
        }
        return ("\(Int(km.rounded()))", "km")
    }

    /// Spoken form for VoiceOver: "850 metres", "2.4 kilometres", "1 kilometre".
    public static func distanceSpoken(_ meters: Double) -> String {
        let parts = distanceParts(meters)
        if parts.unit == "m" { return "\(parts.value) metres" }
        return parts.value == "1" ? "1 kilometre" : "\(parts.value) kilometres"
    }

    /// "8 min", "1 h 05".
    public static func duration(minutes: Int) -> String {
        let minutes = max(0, minutes)
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return "\(minutes / 60) h \(rest < 10 ? "0" : "")\(rest)"
    }

    /// "8 min", "2 h 14 min", "2 h", "3 days". Longer than a day rounds down to whole days.
    public static func span(minutes: Int) -> String {
        let minutes = max(0, minutes)
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 {
            let h = minutes / 60, m = minutes % 60
            return m == 0 ? "\(h) h" : "\(h) h \(m) min"
        }
        let days = minutes / (24 * 60)
        return days == 1 ? "1 day" : "\(days) days"
    }

    /// Relative time from `now`: "now", "in 25 min", "in 2 h 14 min", "3 days ago".
    /// Under a minute either way reads "now". Minutes round to the nearest whole minute.
    public static func relative(_ date: Date, to now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        let minutes = Int((abs(seconds) / 60).rounded())
        if minutes < 1 { return "now" }
        let text = span(minutes: minutes)
        return seconds > 0 ? "in \(text)" : "\(text) ago"
    }

    /// Clock time in NZ 12-hour style: "8:47 pm", "7 am", "12 pm" (midday), "12 am" (midnight).
    /// - Parameter compact: drop ":00" on the hour ("9 pm"). Pass false for "9:00 pm".
    public static func time(_ date: Date, calendar: Calendar = .newZealand, compact: Bool = true) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return clock(hour: c.hour ?? 0, minute: c.minute ?? 0, compact: compact)
    }

    /// Clock time for minutes after midnight, for showing a day's hours: 1260 is "9 pm",
    /// 1440 is "12 am". Values past a day wrap.
    public static func clock(minutesFromMidnight minutes: Int, compact: Bool = true) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return clock(hour: m / 60, minute: m % 60, compact: compact)
    }

    /// A day's spans as "7 am to 9 pm", "6 am to 10 am, 4 pm to 8 pm", "Open 24 hours",
    /// "Closed", "From 8 am", "Hours unknown".
    public static func dayHours(_ day: DayHours) -> String {
        if day.isUnknown { return "Hours unknown" }
        if day.isAllDay { return "Open 24 hours" }
        if day.spans.isEmpty { return "Closed" }
        return day.spans.enumerated().map { i, span in
            let isOpenEnded = day.openEnded && i == day.spans.count - 1
            if isOpenEnded { return "\(i == 0 ? "From" : "from") \(clock(minutesFromMidnight: span.lowerBound))" }
            return "\(clock(minutesFromMidnight: span.lowerBound)) to \(clock(minutesFromMidnight: span.upperBound))"
        }.joined(separator: ", ")
    }

    /// "Mon", "Tue" ... for an ISO weekday (1 = Monday).
    public static func weekdayShort(_ isoWeekday: Int) -> String {
        let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return names[((isoWeekday - 1) % 7 + 7) % 7]
    }

    /// "Monday", "Tuesday" ... for an ISO weekday (1 = Monday).
    public static func weekdayName(_ isoWeekday: Int) -> String {
        let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        return names[((isoWeekday - 1) % 7 + 7) % 7]
    }

    /// Short plain words for a status, as on a status plate:
    ///
    /// - "Open 24 hours"
    /// - "Open until 9 pm", "Open until midnight", "Open until Fri 8 pm" (more than a day away)
    /// - "Closes in 25 min" (within `OpenStatus.closingSoonMinutes`)
    /// - "Open now" (closing time unknown)
    /// - "Closed, opens 7 am" (later today, or overnight within 12 hours)
    /// - "Closed, opens Mon 7 am" (further off)
    /// - "Closed, opens in 20 min" (within an hour)
    /// - "Closed" (next opening unknown)
    /// - "Hours unknown"
    public static func status(_ status: OpenStatus, now: Date, calendar: Calendar = .newZealand) -> String {
        switch status {
        case .alwaysOpen:
            return "Open 24 hours"
        case .open(let closesAt):
            guard let closesAt else { return "Open now" }
            let left = closesAt.timeIntervalSince(now)
            if left <= Double(OpenStatus.closingSoonMinutes) * 60 {
                let minutes = max(1, Int((left / 60).rounded(.up)))
                return "Closes in \(span(minutes: minutes))"
            }
            return "Open until \(moment(closesAt, now: now, calendar: calendar, dayAfter: 24 * 3600))"
        case .closed(let opensAt):
            guard let opensAt else { return "Closed" }
            let wait = opensAt.timeIntervalSince(now)
            if wait <= Double(OpenStatus.closingSoonMinutes) * 60 {
                let minutes = max(1, Int((wait / 60).rounded(.up)))
                return "Closed, opens in \(span(minutes: minutes))"
            }
            return "Closed, opens \(moment(opensAt, now: now, calendar: calendar, dayAfter: 12 * 3600))"
        case .unknown:
            return "Hours unknown"
        }
    }

    /// `status` for a place: member access for gyms, public hours otherwise.
    public static func status(of place: Place, now: Date, calendar: Calendar = .newZealand) -> String {
        status(place.usableStatus(at: now, calendar: calendar), now: now, calendar: calendar)
    }

    // MARK: Internals

    /// "9 pm" when the time is on the same local day as `now`, or within `dayAfter` seconds
    /// and on the next day; otherwise "Mon 9 pm". Midnight reads "midnight".
    private static func moment(_ date: Date, now: Date, calendar: Calendar, dayAfter: TimeInterval) -> String {
        let c = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        let clockText = hour == 0 && minute == 0 ? "midnight" : clock(hour: hour, minute: minute, compact: true)
        // Midnight ends the day before, so judge it by the moment just before.
        let judged = hour == 0 && minute == 0 ? date.addingTimeInterval(-1) : date
        let sameDay = calendar.isDate(judged, inSameDayAs: now)
        let soon = date.timeIntervalSince(now) <= dayAfter
        let nextDay = calendar.date(byAdding: .day, value: 1, to: now).map { calendar.isDate(judged, inSameDayAs: $0) } ?? false
        if sameDay || (soon && nextDay) { return clockText }
        let weekday = OpeningHours.isoWeekday(calendar.component(.weekday, from: judged))
        return "\(weekdayShort(weekday)) \(clockText)"
    }

    private static func clock(hour: Int, minute: Int, compact: Bool) -> String {
        let suffix = hour < 12 ? "am" : "pm"
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        if compact && minute == 0 { return "\(h12) \(suffix)" }
        return "\(h12):\(minute < 10 ? "0" : "")\(minute) \(suffix)"
    }
}

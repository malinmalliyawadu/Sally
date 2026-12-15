import Foundation

// Parser for the subset of the OSM `opening_hours` grammar that New Zealand data uses.
// See https://wiki.openstreetmap.org/wiki/Key:opening_hours/specification
//
// Supported:
//   - "24/7"
//   - weekday selectors: lists and ranges, wrapping ranges ("Fr-Mo", "Su-Sa"), any case, and
//     English abbreviations ("Mon", "Tues") as well as the OSM two-letter forms
//   - "PH" and "SH" (public and school holidays): accepted and ignored, because Sally has no
//     holiday calendar; a rule that only names holidays is dropped
//   - date selectors: months and month ranges ("Oct-Mar"), single dates ("Dec 25"), date
//     ranges inside a month ("Dec 17-21") and across months ("Oct 24-Apr 30"), with or
//     without a trailing colon
//   - time spans, several per rule, spans past midnight ("18:00-02:00", "Mo-Su 09:30-08:30"),
//     "24:00" and "00:00" as closing times, open ends ("08:00+")
//   - modifiers "open", "off", "closed" and "unknown"; comments in double quotes (ignored)
//   - ";" rules (a later rule replaces earlier ones for the days it names) and ","
//     additional rules (added to the days they name)
//   - "sunrise", "sunset", "dawn", "dusk": the days that rule names become unknown rather
//     than guessed
//
// Not supported, and therefore unknown: "||" fallback rules, week numbers, years, nth
// weekday of a month ("Su[1]"), day offsets ("-1 day"), "easter", bare points in time.

struct OHTimeSpan: Hashable, Sendable {
    /// Minutes from the local midnight of the day the rule names.
    var start: Int
    /// May exceed 1440 for spans that run past midnight. At most 2880.
    var end: Int
    /// "08:00+": opens at `start`, closing time not given.
    var openEnded: Bool
}

struct OHDateRange: Hashable, Sendable {
    var startMonth: Int
    var startDay: Int
    var endMonth: Int
    var endDay: Int

    /// Encoded as month * 100 + day so ranges compare simply, wrapping over the new year.
    func contains(month: Int, day: Int) -> Bool {
        let v = month * 100 + day
        let s = startMonth * 100 + startDay
        let e = endMonth * 100 + endDay
        return s <= e ? (v >= s && v <= e) : (v >= s || v <= e)
    }

    /// A short exception (a holiday or a few days) rather than a season.
    var isShortException: Bool {
        guard startMonth == endMonth, endDay >= startDay else { return false }
        return endDay - startDay < 7
    }
}

enum OHModifier: Hashable, Sendable {
    case open
    case closed
    case unknown
}

struct OHRule: Hashable, Sendable {
    /// Joined with "," to the rule before: adds to its days instead of replacing them.
    var additional = false
    /// Nil means every date.
    var dates: [OHDateRange]?
    /// Weekdays 1 = Monday ... 7 = Sunday. Nil means every day.
    var weekdays: Set<Int>?
    /// Nil means the whole day.
    var times: [OHTimeSpan]?
    var modifier: OHModifier = .open
}

/// One evaluated day.
struct OHDay: Hashable, Sendable {
    var spans: [OHTimeSpan] = []
    var unknown = false
}

enum OpeningHoursParser {
    /// Parses a full value. Nil when any part of it is outside the supported subset, or when
    /// nothing in it says anything about opening times (a bare comment, say).
    static func parse(_ raw: String) -> [OHRule]? {
        var text = raw.lowercased()
        // Dashes people type instead of hyphen-minus, and odd spaces.
        for (from, to) in [("\u{2013}", "-"), ("\u{2014}", "-"), ("\u{2212}", "-"), ("\u{2010}", "-"),
                           ("\u{00A0}", " "), ("\u{202F}", " "), ("\t", " "), ("\n", " ")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        var scanner = OHScanner(Array(text.utf8))
        var rules: [OHRule] = []
        var nextIsAdditional = false
        while true {
            scanner.skipSpaces()
            if scanner.atEnd { break }
            if scanner.peek == UInt8(ascii: ";") { scanner.advance(); nextIsAdditional = false; continue }
            guard let parsed = parseRule(&scanner) else { return nil }
            var rule = parsed.rule
            rule.additional = nextIsAdditional
            if let rule = parsed.keep ? rule : nil { rules.append(rule) }
            scanner.skipSpaces()
            if scanner.atEnd { break }
            switch scanner.peek {
            case UInt8(ascii: ";"):
                scanner.advance()
                nextIsAdditional = false
            case UInt8(ascii: ","):
                scanner.advance()
                nextIsAdditional = true
            default:
                return nil  // "||" fallback rules and anything unexpected
            }
        }
        return rules.isEmpty ? nil : rules
    }

    /// Parses one rule. `keep` is false for rules that carry no usable information for
    /// Sally (holiday-only rules, bare comments).
    private static func parseRule(_ s: inout OHScanner) -> (rule: OHRule, keep: Bool)? {
        var rule = OHRule()
        var namedSomething = false
        var holidayOnly = false

        s.skipSpaces()
        if s.consume("24/7") {
            rule.times = [OHTimeSpan(start: 0, end: 1440, openEnded: false)]
            namedSomething = true
        } else {
            // Date selector.
            if let word = s.peekWord(), month(word) != nil {
                guard let dates = parseDates(&s) else { return nil }
                rule.dates = dates
                namedSomething = true
                s.skipSpaces()
                _ = s.consume(":")
                s.skipSpaces()
            }
            // Weekday selector (with holidays).
            if let word = s.peekWord(), weekday(word) != nil || word == "ph" || word == "sh" {
                guard let (days, sawHoliday) = parseWeekdays(&s) else { return nil }
                if days.isEmpty {
                    holidayOnly = sawHoliday
                } else {
                    rule.weekdays = days
                }
                namedSomething = true
                s.skipSpaces()
                _ = s.consume(":")
                s.skipSpaces()
            }
            // Time selector.
            s.skipSpaces()
            if let c = s.peek, OHScanner.isDigit(c) || c == UInt8(ascii: "(") || isSolarWord(s.peekWord()) {
                guard let times = parseTimes(&s) else { return nil }
                if let times {
                    rule.times = times
                } else {
                    rule.modifier = .unknown
                }
                namedSomething = true
            }
        }
        // Modifier.
        s.skipSpaces()
        if let word = s.peekWord() {
            switch word {
            case "open": s.advance(by: word.utf8.count); namedSomething = true
            case "off", "closed": s.advance(by: word.utf8.count); rule.modifier = .closed; namedSomething = true
            case "unknown": s.advance(by: word.utf8.count); rule.modifier = .unknown; namedSomething = true
            default: return nil
            }
        }
        // Comment.
        s.skipSpaces()
        if s.peek == UInt8(ascii: "\"") {
            guard s.skipQuoted() else { return nil }
        }
        if rule.modifier == .unknown && rule.times != nil { rule.times = nil }
        let keep = namedSomething && !holidayOnly
        return (rule, keep)
    }

    private static func isSolarWord(_ word: String?) -> Bool {
        guard let word else { return false }
        return ["sunrise", "sunset", "dawn", "dusk"].contains(word)
    }

    // MARK: Dates

    private static func parseDates(_ s: inout OHScanner) -> [OHDateRange]? {
        var ranges: [OHDateRange] = []
        while true {
            s.skipSpaces()
            guard let word = s.peekWord(), let m1 = month(word) else { return nil }
            s.advance(by: word.utf8.count)
            s.skipSpaces()
            var d1: Int?
            if let n = s.peekNumberNotTime() { s.advance(by: n.length); d1 = n.value }
            s.skipSpaces()
            var range: OHDateRange
            if s.peek == UInt8(ascii: "-"), !s.hyphenStartsTime() {
                s.advance()
                s.skipSpaces()
                if let w2 = s.peekWord(), let m2 = month(w2) {
                    s.advance(by: w2.utf8.count)
                    s.skipSpaces()
                    var d2: Int?
                    if let n = s.peekNumberNotTime() { s.advance(by: n.length); d2 = n.value }
                    range = OHDateRange(startMonth: m1, startDay: d1 ?? 1, endMonth: m2, endDay: d2 ?? 31)
                } else if let n = s.peekNumberNotTime(), d1 != nil {
                    s.advance(by: n.length)
                    range = OHDateRange(startMonth: m1, startDay: d1 ?? 1, endMonth: m1, endDay: n.value)
                } else {
                    return nil
                }
            } else {
                range = OHDateRange(startMonth: m1, startDay: d1 ?? 1, endMonth: m1, endDay: d1 ?? 31)
            }
            guard (1...31).contains(range.startDay), (1...31).contains(range.endDay) else { return nil }
            ranges.append(range)
            s.skipSpaces()
            // A comma continues the list only when another month follows.
            if s.peek == UInt8(ascii: ","), let next = s.peekWord(afterSkipping: 1), month(next) != nil {
                s.advance()
                continue
            }
            return ranges
        }
    }

    // MARK: Weekdays

    private static func parseWeekdays(_ s: inout OHScanner) -> (Set<Int>, Bool)? {
        var days = Set<Int>()
        var sawHoliday = false
        while true {
            s.skipSpaces()
            guard let word = s.peekWord() else { return nil }
            if word == "ph" || word == "sh" {
                s.advance(by: 2)
                sawHoliday = true
                // "PH +1 day" and similar offsets are outside the subset.
                s.skipSpaces()
                if s.peek == UInt8(ascii: "+") { return nil }
            } else if let d1 = weekday(word) {
                s.advance(by: word.utf8.count)
                if s.peek == UInt8(ascii: "[") { return nil }  // nth weekday of the month
                s.skipSpaces()
                if s.peek == UInt8(ascii: "-") {
                    s.advance()
                    s.skipSpaces()
                    guard let w2 = s.peekWord(), let d2 = weekday(w2) else { return nil }
                    s.advance(by: w2.utf8.count)
                    if s.peek == UInt8(ascii: "[") { return nil }
                    var d = d1
                    while true {
                        days.insert(d)
                        if d == d2 { break }
                        d = d % 7 + 1
                    }
                } else {
                    days.insert(d1)
                }
            } else {
                return nil
            }
            s.skipSpaces()
            if s.peek == UInt8(ascii: ","), let next = s.peekWord(afterSkipping: 1),
               weekday(next) != nil || next == "ph" || next == "sh" {
                // After a weekday a comma always continues the list ("Mo-We, Fr 09:00").
                // Additional rules (", Sa 09:00-13:00") can only start after times.
                s.advance()
                continue
            }
            return (days, sawHoliday)
        }
    }

    // MARK: Times

    /// `.some(nil)` when the times use sunrise or sunset (unknown for those days).
    private static func parseTimes(_ s: inout OHScanner) -> [OHTimeSpan]?? {
        var spans: [OHTimeSpan] = []
        var solar = false
        while true {
            s.skipSpaces()
            if s.peek == UInt8(ascii: "(") || isSolarWord(s.peekWord()) {
                solar = true
                guard skipSolarSpan(&s) else { return nil }
            } else {
                guard let start = s.parseClock(), start < 1440 else { return nil }
                s.skipSpaces()
                if s.peek == UInt8(ascii: "+") {
                    s.advance()
                    spans.append(OHTimeSpan(start: start, end: 1440, openEnded: true))
                } else if s.peek == UInt8(ascii: "-") {
                    s.advance()
                    s.skipSpaces()
                    if s.peek == UInt8(ascii: "(") || isSolarWord(s.peekWord()) {
                        solar = true
                        guard skipSolarSpan(&s) else { return nil }
                    } else {
                        guard var end = s.parseClock(), end <= 2880 else { return nil }
                        if end == 1439 { end = 1440 }  // "23:59" means "until midnight"
                        if end <= start { end += 1440 }  // past midnight; "00:00-00:00" is all day
                        guard end <= 2880 else { return nil }
                        var openEnded = false
                        if s.peek == UInt8(ascii: "+") { s.advance(); openEnded = true }
                        spans.append(OHTimeSpan(start: start, end: end, openEnded: openEnded))
                    }
                } else {
                    return nil  // a bare point in time
                }
            }
            s.skipSpaces()
            if s.peek == UInt8(ascii: ","), let c = s.peek(afterSkipping: 1),
               OHScanner.isDigit(c) || c == UInt8(ascii: "(") || isSolarWord(s.peekWord(afterSkipping: 1)) {
                s.advance()
                continue
            }
            return solar ? .some(nil) : .some(spans)
        }
    }

    /// Skips one span that uses solar events: "sunrise-sunset", "(sunrise+01:00)-20:00".
    private static func skipSolarSpan(_ s: inout OHScanner) -> Bool {
        var depth = 0
        var consumed = false
        while let c = s.peek {
            if c == UInt8(ascii: "(") { depth += 1 }
            else if c == UInt8(ascii: ")") { depth -= 1; if depth < 0 { return false } }
            else if depth == 0, c == UInt8(ascii: ";") || c == UInt8(ascii: ",") || c == UInt8(ascii: " ")
                        || c == UInt8(ascii: "\"") { break }
            s.advance()
            consumed = true
        }
        return consumed && depth == 0
    }

    // MARK: Vocabulary

    static func weekday(_ word: String) -> Int? {
        guard word.count >= 2 else { return nil }
        let names = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        for (i, name) in names.enumerated() where name.hasPrefix(word) { return i + 1 }
        // Common shortenings that are not prefixes.
        switch word {
        case "tues": return 2
        case "weds": return 3
        case "thur", "thurs": return 4
        default: return nil
        }
    }

    static func month(_ word: String) -> Int? {
        guard word.count >= 3 else { return nil }
        let names = ["january", "february", "march", "april", "may", "june", "july", "august",
                     "september", "october", "november", "december"]
        for (i, name) in names.enumerated() where name.hasPrefix(word) { return i + 1 }
        if word == "sept" { return 9 }
        return nil
    }
}

/// Byte scanner over a lowercased ASCII-ish string.
struct OHScanner {
    private let bytes: [UInt8]
    private var i = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    var atEnd: Bool { i >= bytes.count }
    var peek: UInt8? { i < bytes.count ? bytes[i] : nil }

    mutating func advance(by n: Int = 1) { i = min(bytes.count, i + n) }

    mutating func skipSpaces() {
        while let c = peek, c == UInt8(ascii: " ") { i += 1 }
    }

    mutating func consume(_ literal: String) -> Bool {
        let l = Array(literal.utf8)
        guard i + l.count <= bytes.count, Array(bytes[i..<(i + l.count)]) == l else { return false }
        i += l.count
        return true
    }

    static func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
    static func isLetter(_ c: UInt8) -> Bool { c >= 97 && c <= 122 }

    /// The run of letters at the cursor, if any.
    func peekWord(at start: Int? = nil) -> String? {
        var j = start ?? i
        let s = j
        while j < bytes.count, Self.isLetter(bytes[j]) { j += 1 }
        guard j > s else { return nil }
        return String(decoding: bytes[s..<j], as: UTF8.self)
    }

    /// The word after skipping `n` bytes and any spaces.
    func peekWord(afterSkipping n: Int) -> String? {
        var j = i + n
        while j < bytes.count, bytes[j] == UInt8(ascii: " ") { j += 1 }
        return peekWord(at: j)
    }

    /// The byte after skipping `n` bytes and any spaces.
    func peek(afterSkipping n: Int) -> UInt8? {
        var j = i + n
        while j < bytes.count, bytes[j] == UInt8(ascii: " ") { j += 1 }
        return j < bytes.count ? bytes[j] : nil
    }

    /// A run of digits that is not the start of a clock time ("25", not "08:00").
    func peekNumberNotTime() -> (value: Int, length: Int)? {
        var j = i
        while j < bytes.count, Self.isDigit(bytes[j]) { j += 1 }
        guard j > i, j - i <= 2 else { return nil }
        // "08:00" is a time; "26:" (a date before a colon, as in "Dec 26: off") is not.
        if j + 1 < bytes.count, bytes[j] == UInt8(ascii: ":"), Self.isDigit(bytes[j + 1]) { return nil }
        var v = 0
        for k in i..<j { v = v * 10 + Int(bytes[k] - 48) }
        return (v, j - i)
    }

    /// True when the hyphen at the cursor is followed by something that is not a date part,
    /// for example in "Dec 25-26" it is a date part, in "Dec 25 - 08:00" it is not valid.
    func hyphenStartsTime() -> Bool {
        var j = i + 1
        while j < bytes.count, bytes[j] == UInt8(ascii: " ") { j += 1 }
        var k = j
        while k < bytes.count, Self.isDigit(bytes[k]) { k += 1 }
        return k > j && k < bytes.count && bytes[k] == UInt8(ascii: ":")
    }

    /// "7:00", "07:00", "24:00", up to "48:00". Minutes from midnight.
    mutating func parseClock() -> Int? {
        var j = i
        var h = 0
        let hs = j
        while j < bytes.count, Self.isDigit(bytes[j]) { h = h * 10 + Int(bytes[j] - 48); j += 1 }
        guard j - hs >= 1, j - hs <= 2, j < bytes.count, bytes[j] == UInt8(ascii: ":") else { return nil }
        j += 1
        guard j + 2 <= bytes.count, Self.isDigit(bytes[j]), Self.isDigit(bytes[j + 1]) else { return nil }
        let m = Int(bytes[j] - 48) * 10 + Int(bytes[j + 1] - 48)
        j += 2
        if j < bytes.count, Self.isDigit(bytes[j]) { return nil }
        guard m < 60, h <= 48 else { return nil }
        i = j
        return h * 60 + m
    }

    /// Skips a double-quoted comment. False if it is not closed.
    mutating func skipQuoted() -> Bool {
        guard peek == UInt8(ascii: "\"") else { return false }
        var j = i + 1
        while j < bytes.count, bytes[j] != UInt8(ascii: "\"") { j += 1 }
        guard j < bytes.count else { return false }
        i = j + 1
        return true
    }
}

// MARK: - Evaluation

extension [OHRule] {
    /// Evaluates the rules for one day. With `date` nil, rules restricted to dates are skipped.
    func evaluate(weekday: Int, month: Int?, day: Int?) -> OHDay {
        var result = OHDay()
        for rule in self {
            if let dates = rule.dates {
                guard let month, let day, dates.contains(where: { $0.contains(month: month, day: day) }) else {
                    continue
                }
            }
            if let weekdays = rule.weekdays, !weekdays.contains(weekday) { continue }
            if !rule.additional && !(rule.modifier == .closed && rule.times != nil) {
                result = OHDay()
            }
            switch rule.modifier {
            case .unknown:
                result.spans = []
                result.unknown = true
            case .closed:
                if let times = rule.times {
                    result.spans = subtract(times, from: result.spans)
                } else {
                    result = OHDay()
                }
            case .open:
                result.unknown = false
                result.spans += rule.times ?? [OHTimeSpan(start: 0, end: 1440, openEnded: false)]
            }
        }
        result.spans = merge(result.spans)
        return result
    }

    /// Sorted, with overlapping or touching spans joined.
    private func merge(_ spans: [OHTimeSpan]) -> [OHTimeSpan] {
        let sorted = spans.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        var out: [OHTimeSpan] = []
        for span in sorted {
            if var last = out.last, span.start <= last.end {
                if span.end > last.end || (span.end == last.end && span.openEnded) {
                    last.end = Swift.max(last.end, span.end)
                    last.openEnded = span.openEnded
                }
                out[out.count - 1] = last
            } else {
                out.append(span)
            }
        }
        return out
    }

    private func subtract(_ cuts: [OHTimeSpan], from spans: [OHTimeSpan]) -> [OHTimeSpan] {
        var current = spans
        for cut in cuts {
            var next: [OHTimeSpan] = []
            for span in current {
                if cut.end <= span.start || cut.start >= span.end {
                    next.append(span)
                    continue
                }
                if cut.start > span.start {
                    next.append(OHTimeSpan(start: span.start, end: cut.start, openEnded: false))
                }
                if cut.end < span.end {
                    next.append(OHTimeSpan(start: cut.end, end: span.end, openEnded: span.openEnded))
                }
            }
            current = next
        }
        return current
    }
}

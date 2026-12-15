import Foundation
import Testing
@testable import SallyCore

@Suite("Format")
struct FormatTests {
    @Test(arguments: [
        (0.0, "50 m"), (10, "50 m"), (74, "50 m"), (76, "100 m"), (849, "850 m"), (949, "950 m"),
        (950, "1.0 km"), (2_449, "2.4 km"), (2_450, "2.5 km"), (9_940, "9.9 km"), (9_960, "10 km"),
        (10_400, "10 km"), (11_000, "11 km"), (119_600, "120 km"), (-20, "50 m"), (.nan, "50 m"),
    ] as [(Double, String)])
    func `distance`(meters: Double, expected: String) {
        #expect(Format.distance(meters) == expected)
    }

    @Test func `distance parts and spoken distance`() {
        #expect(Format.distanceParts(2_400) == ("2.4", "km"))
        #expect(Format.distanceParts(850) == ("850", "m"))
        #expect(Format.distanceSpoken(850) == "850 metres")
        #expect(Format.distanceSpoken(2_400) == "2.4 kilometres")
        #expect(Format.distanceSpoken(15_000) == "15 kilometres")
    }

    @Test(arguments: [(0, "0 min"), (8, "8 min"), (59, "59 min"), (60, "1 h 00"), (65, "1 h 05"), (134, "2 h 14"), (-5, "0 min")] as [(Int, String)])
    func `duration`(minutes: Int, expected: String) {
        #expect(Format.duration(minutes: minutes) == expected)
    }

    @Test(arguments: [(8, "8 min"), (60, "1 h"), (134, "2 h 14 min"), (1_439, "23 h 59 min"), (1_440, "1 day"), (4_400, "3 days")] as [(Int, String)])
    func `span`(minutes: Int, expected: String) {
        #expect(Format.span(minutes: minutes) == expected)
    }

    @Test func `relative times`() {
        let now = nz(2026, 12, 15, 12)
        #expect(Format.relative(now.addingTimeInterval(20), to: now) == "now")
        #expect(Format.relative(now.addingTimeInterval(25 * 60), to: now) == "in 25 min")
        #expect(Format.relative(now.addingTimeInterval(134 * 60), to: now) == "in 2 h 14 min")
        #expect(Format.relative(now.addingTimeInterval(-3 * 86_400 - 600), to: now) == "3 days ago")
        #expect(Format.relative(now.addingTimeInterval(-90 * 60), to: now) == "1 h 30 min ago")
        #expect(Format.relative(now.addingTimeInterval(-86_400), to: now) == "1 day ago")
    }

    @Test(arguments: [
        ((20, 47), "8:47 pm"), ((21, 0), "9 pm"), ((7, 5), "7:05 am"), ((0, 0), "12 am"), ((12, 0), "12 pm"),
        ((12, 30), "12:30 pm"), ((23, 59), "11:59 pm"),
    ] as [((Int, Int), String)])
    func `clock time in NZ 12-hour style`(time: (Int, Int), expected: String) {
        #expect(Format.time(nz(2026, 12, 15, time.0, time.1)) == expected)
    }

    @Test func `clock time options`() {
        #expect(Format.time(nz(2026, 12, 15, 21), compact: false) == "9:00 pm")
        #expect(Format.clock(minutesFromMidnight: 1260) == "9 pm")
        #expect(Format.clock(minutesFromMidnight: 1440) == "12 am")
        #expect(Format.clock(minutesFromMidnight: 1560) == "2 am")
        #expect(Format.clock(minutesFromMidnight: -60) == "11 pm")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        #expect(Format.time(iso("2026-12-15T07:47:00Z"), calendar: utc) == "7:47 am")
        #expect(Format.time(iso("2026-12-15T07:47:00Z")) == "8:47 pm")
    }

    @Test func `day hours`() {
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [420...1260])) == "7 am to 9 pm")
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [360...600, 960...1200])) == "6 am to 10 am, 4 pm to 8 pm")
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [0...1440])) == "Open 24 hours")
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [])) == "Closed")
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [1080...1560])) == "6 pm to 2 am")
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [480...1440], openEnded: true, isUnknown: false)) == "From 8 am")
        #expect(Format.dayHours(DayHours(weekday: 1, spans: [], openEnded: false, isUnknown: true)) == "Hours unknown")
        #expect(Format.weekdayShort(1) == "Mon" && Format.weekdayShort(7) == "Sun" && Format.weekdayName(3) == "Wednesday")
    }

    @Test func `status phrasing`() {
        let now = nz(2026, 12, 15, 12)  // Tuesday noon
        func say(_ s: OpenStatus, _ at: Date = nz(2026, 12, 15, 12)) -> String { Format.status(s, now: at) }
        #expect(say(.alwaysOpen) == "Open 24 hours")
        #expect(say(.open(closesAt: nz(2026, 12, 15, 21))) == "Open until 9 pm")
        #expect(say(.open(closesAt: nz(2026, 12, 15, 21, 30))) == "Open until 9:30 pm")
        #expect(say(.open(closesAt: nz(2026, 12, 15, 12, 25))) == "Closes in 25 min")
        #expect(say(.open(closesAt: nz(2026, 12, 15, 13))) == "Closes in 1 h")
        #expect(say(.open(closesAt: nz(2026, 12, 16, 0))) == "Open until midnight")
        #expect(say(.open(closesAt: nz(2026, 12, 16, 2)), nz(2026, 12, 15, 23)) == "Open until 2 am")
        #expect(say(.open(closesAt: nz(2026, 12, 18, 20))) == "Open until Fri 8 pm")
        #expect(say(.open(closesAt: nil)) == "Open now")
        #expect(say(.closed(opensAt: nz(2026, 12, 15, 17))) == "Closed, opens 5 pm")
        #expect(say(.closed(opensAt: nz(2026, 12, 16, 7)), nz(2026, 12, 15, 22)) == "Closed, opens 7 am")
        #expect(say(.closed(opensAt: nz(2026, 12, 21, 7)), nz(2026, 12, 19, 12)) == "Closed, opens Mon 7 am")
        #expect(say(.closed(opensAt: nz(2026, 12, 16, 7)), nz(2026, 12, 15, 12)) == "Closed, opens Wed 7 am")
        #expect(say(.closed(opensAt: nz(2026, 12, 15, 12, 20))) == "Closed, opens in 20 min")
        #expect(say(.closed(opensAt: nil)) == "Closed")
        #expect(say(.unknown) == "Hours unknown")
        _ = now
    }

    @Test func `status phrasing for a place uses member access for gyms`() {
        let now = nz(2026, 12, 15, 23)
        let gym = makePlace("g", .gym, lat: -41, lon: 174, hours: "Mo-Fr 09:00-17:00", gym: GymInfo(chain: .snap, access24h: true))
        #expect(Format.status(of: gym, now: now) == "Open 24 hours")
        let shop = makePlace("s", .supermarket, lat: -41, lon: 174, hours: "Mo-Su 07:00-22:00")
        #expect(Format.status(of: shop, now: now) == "Closed, opens 7 am")
    }

    @Test func `no output ever contains an em dash`() {
        var outputs: [String] = []
        let now = nz(2026, 12, 15, 12)
        for m in stride(from: 0.0, to: 300_000, by: 777) { outputs.append(Format.distance(m)) }
        for s: OpenStatus in [.alwaysOpen, .open(closesAt: nil), .open(closesAt: now.addingTimeInterval(9_000)),
                              .closed(opensAt: now.addingTimeInterval(400_000)), .closed(opensAt: nil), .unknown] {
            outputs.append(Format.status(s, now: now))
        }
        outputs.append(Format.relative(now.addingTimeInterval(-500_000), to: now))
        #expect(outputs.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("\u{2013}") })
    }
}

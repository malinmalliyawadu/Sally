import Foundation
import Testing
@testable import SallyCore

private func all(_ s: String) -> [String] { Array(repeating: s, count: 7) }

@Suite("Opening hours parsing")
struct OpeningHoursParsingTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let raw: String
        let week: [String]
        var testDescription: String { raw }
    }

    static let cases: [Case] = [
        Case(raw: "24/7", week: all("00:00-24:00")),
        Case(raw: "Mo-Fr 07:00-21:00", week: ["07:00-21:00", "07:00-21:00", "07:00-21:00", "07:00-21:00", "07:00-21:00", "off", "off"]),
        Case(raw: "Sa,Su 10:00-16:00", week: ["off", "off", "off", "off", "off", "10:00-16:00", "10:00-16:00"]),
        Case(raw: "Fr-Mo 09:00-17:00", week: ["09:00-17:00", "off", "off", "off", "09:00-17:00", "09:00-17:00", "09:00-17:00"]),
        Case(raw: "Su-Sa 08:00-20:00", week: all("08:00-20:00")),
        Case(raw: "Mo-Fr 06:00-10:00,16:00-20:00", week: Array(repeating: "06:00-10:00,16:00-20:00", count: 5) + ["off", "off"]),
        Case(raw: "Mo-Fr 08:00-17:00; Fr 08:00-20:00", week: ["08:00-17:00", "08:00-17:00", "08:00-17:00", "08:00-17:00", "08:00-20:00", "off", "off"]),
        Case(raw: "06:00-22:00", week: all("06:00-22:00")),
        Case(raw: "Mo-Su 07:00-22:00", week: all("07:00-22:00")),
        Case(raw: "Mo-Sa 09:00-17:00; Su off", week: Array(repeating: "09:00-17:00", count: 6) + ["off"]),
        Case(raw: "Mo-Fr 09:00-17:00; We closed", week: ["09:00-17:00", "09:00-17:00", "off", "09:00-17:00", "09:00-17:00", "off", "off"]),
        Case(raw: "Fr,Sa 18:00-02:00", week: ["off", "off", "off", "off", "18:00-26:00", "18:00-26:00", "off"]),
        Case(raw: "00:00-24:00", week: all("00:00-24:00")),
        Case(raw: "Mo-Su 00:00-00:00", week: all("00:00-24:00")),
        Case(raw: "Mo-Su 06:00-00:00", week: all("06:00-24:00")),
        Case(raw: "Mo-Su 06:00-23:59", week: all("06:00-24:00")),
        Case(raw: "Mo-Su 09:30-08:30", week: all("09:30-32:30")),
        Case(raw: "Mo-Su,PH 07:00-22:00", week: all("07:00-22:00")),
        Case(raw: "PH,Mo-Su 07:00-22:00", week: all("07:00-22:00")),
        Case(raw: "PH off; Mo-Fr 09:00-17:00", week: Array(repeating: "09:00-17:00", count: 5) + ["off", "off"]),
        Case(raw: "Mo-Fr 09:00-18:00; Sa 09:00-17:30; PH off", week: Array(repeating: "09:00-18:00", count: 5) + ["09:00-17:30", "off"]),
        Case(raw: "Mo-Fr 06:00-20:00; PH,Sa,Su 07:00-20:00", week: Array(repeating: "06:00-20:00", count: 5) + ["07:00-20:00", "07:00-20:00"]),
        Case(raw: "Mo-Fr 08:00-17:00 \"staff on site\"", week: Array(repeating: "08:00-17:00", count: 5) + ["off", "off"]),
        Case(raw: "08:00+", week: all("08:00+")),
        Case(raw: "Mo-Su,PH 00:00+", week: all("00:00+")),
        Case(raw: "Mo-Fr 08:00-17:00; Sa sunrise-sunset", week: Array(repeating: "08:00-17:00", count: 5) + ["?", "off"]),
        Case(raw: "Mo-Fr 08:00-17:00; Sa (sunrise+01:00)-18:00", week: Array(repeating: "08:00-17:00", count: 5) + ["?", "off"]),
        Case(raw: "  mo-fr  07:00 - 21:00 ", week: Array(repeating: "07:00-21:00", count: 5) + ["off", "off"]),
        Case(raw: "07:00- 21:00", week: all("07:00-21:00")),
        Case(raw: "Mo-We, Fr, Sa 09:00-18:00; Fr 09:00-18:30; Su 10:00-17:00",
             week: ["09:00-18:00", "09:00-18:00", "09:00-18:00", "off", "09:00-18:30", "09:00-18:00", "10:00-17:00"]),
        Case(raw: "Mo-Fr 09:00-17:30, Sa 09:00-13:00", week: Array(repeating: "09:00-17:30", count: 5) + ["09:00-13:00", "off"]),
        Case(raw: "Mo-Sa 07:00-22:00, Su 07:00-21:00", week: Array(repeating: "07:00-22:00", count: 6) + ["07:00-21:00"]),
        Case(raw: "Mo-Fr 08:00-12:00, Mo-Fr 13:00-17:00", week: Array(repeating: "08:00-12:00,13:00-17:00", count: 5) + ["off", "off"]),
        Case(raw: "closed", week: all("off")),
        Case(raw: "off", week: all("off")),
        Case(raw: "Mo-Fr 08:00-18:00; We 12:00-14:00 off", week: ["08:00-18:00", "08:00-18:00", "08:00-12:00,14:00-18:00", "08:00-18:00", "08:00-18:00", "off", "off"]),
        Case(raw: "Mo-Sa 08:00-21:00;Mo-Su,PH 07:00-21:00;PH open", week: all("07:00-21:00")),
        Case(raw: "24/7; PH open", week: all("00:00-24:00")),
        Case(raw: "Mon-Fri 9:00-17:00", week: Array(repeating: "09:00-17:00", count: 5) + ["off", "off"]),
        Case(raw: "Monday-Friday 09:00-17:00; Saturday 10:00-14:00", week: Array(repeating: "09:00-17:00", count: 5) + ["10:00-14:00", "off"]),
        Case(raw: "Mo\u{2013}Fr 08:00\u{2013}17:00", week: Array(repeating: "08:00-17:00", count: 5) + ["off", "off"]),
        Case(raw: "Tu-Su 07:00-22:00;Mo 13:00-22:00", week: ["13:00-22:00"] + Array(repeating: "07:00-22:00", count: 6)),
        Case(raw: "Mo-Th,Sa 08:00-21:00; Fr,Su off", week: ["08:00-21:00", "08:00-21:00", "08:00-21:00", "08:00-21:00", "off", "08:00-21:00", "off"]),
        Case(raw: "Mo-Su 09:00-12:00,15:00-17:00", week: all("09:00-12:00,15:00-17:00")),
        Case(raw: "Mo-Fr 08:00-12:00,11:00-14:00", week: Array(repeating: "08:00-14:00", count: 5) + ["off", "off"]),
        Case(raw: "Mo-Fr", week: Array(repeating: "00:00-24:00", count: 5) + ["off", "off"]),
        Case(raw: "Mo-Su 07:00-22:00; Su unknown", week: Array(repeating: "07:00-22:00", count: 6) + ["?"]),
        Case(raw: "Mo-Su 09:00-16:00; Dec 25 off", week: all("09:00-16:00")),
        Case(raw: "Mo-Su; Mo-Fr 07:00-09:00", week: Array(repeating: "07:00-09:00", count: 5) + ["00:00-24:00", "00:00-24:00"]),
    ]

    @Test(arguments: cases)
    func `weekly hours`(c: Case) {
        let hours = OpeningHours(c.raw)
        #expect(hours.isRecognized)
        #expect(describe(hours.week) == c.week)
    }

    @Test(arguments: [
        "", "   ", "unknown", "sunrise-sunset", "\"during train times\"", "\"Winter 800-1700, Summer 600-2000\"",
        "Mo-Fr 08:00", "Mo-Fr 8-17", "Mo-Fr 25:00-26:00", "Mo-Fr 08:00-17:00; foo",
        "Sep Su[-1]-Apr Su[1] -1 day: 07:00-20:30; Apr Su[1]-Sep Su[-1] -1 day: 07:30-19:30",
        "Mo-Fr 05:00-11:00 open \"store\"; Sa,Su 06:00-11:00 open \"store\" || 24/7 open \"pump\"",
        "week 01-10 Mo 08:00-12:00", "2026 Dec 25 off", "easter off", "PH off", "PH 10:00-14:00",
        "Mo-Fr 08:00-17:00 \"unterminated", "Mo-Fr 08:61-17:00", "Mo-Fr 08:00-50:00", "\u{1F4A5}",
        "Mo[1] 08:00-12:00", "PH +1 day off", ";;;", ",",
    ])
    func `unparseable strings give no week and unknown status`(raw: String) {
        let hours = OpeningHours(raw)
        #expect(hours.week == nil)
        #expect(!hours.isRecognized)
        #expect(!hours.isAlwaysOpen)
        #expect(hours.status(at: nz(2026, 12, 15, 10)) == .unknown)
        #expect(hours.week(containing: nz(2026, 12, 15)) == nil)
    }

    @Test(arguments: [
        ("24/7", true), (" 24/7 ", true), ("00:00-24:00", true), ("Mo-Su 00:00-24:00", true),
        ("Mo-Su,PH 00:00-00:00", true), ("24/7; PH open", true), ("Mo-Fr 00:00-24:00; Sa,Su 00:00-24:00", true),
        ("Mo-Su 00:00-23:59", true), ("Mo-Su 00:00+", false), ("Mo-Sa 00:00-24:00", false),
        ("24/7; Dec 25 off", false), ("Mo-Su 06:00-24:00", false),
    ])
    func `always open detection`(raw: String, expected: Bool) {
        #expect(OpeningHours(raw).isAlwaysOpen == expected)
    }

    @Test func `seasonal hours have no fixed week but resolve for a given week`() {
        let hours = OpeningHours("Oct-Mar: 07:00-21:00; Apr-Sep: 07:00-19:00")
        #expect(hours.isRecognized)
        #expect(hours.variesByDate)
        #expect(hours.week == nil)
        #expect(describe(hours.week(containing: nz(2026, 12, 15))) == all("07:00-21:00"))
        #expect(describe(hours.week(containing: nz(2026, 6, 15))) == all("07:00-19:00"))
        // The week of 28 Sep to 4 Oct 2026 straddles the change.
        #expect(describe(hours.week(containing: nz(2026, 9, 30))) ==
            ["07:00-19:00", "07:00-19:00", "07:00-19:00", "07:00-21:00", "07:00-21:00", "07:00-21:00", "07:00-21:00"])
        #expect(hours.day(containing: nz(2026, 10, 1))?.spans == [420...1260])
    }

    @Test func `month and date selectors`() {
        let hours = OpeningHours("Oct-Apr Mo-Su,PH 07:00-21:00; May-Sep Mo-Su,PH 07:00-19:30; Dec 25 off; Apr 25 13:00-21:00")
        #expect(hours.isRecognized)
        #expect(hours.day(containing: nz(2026, 12, 24))?.spans == [420...1260])
        #expect(hours.day(containing: nz(2026, 12, 25))?.isClosed == true)
        #expect(hours.day(containing: nz(2027, 4, 25))?.spans == [780...1260])
        #expect(hours.day(containing: nz(2026, 7, 1))?.spans == [420...1170])

        let range = OpeningHours("Oct 24-Apr 30: Mo-Su 00:00-24:00")
        #expect(range.day(containing: nz(2026, 10, 23))?.isClosed == true)
        #expect(range.day(containing: nz(2026, 10, 24))?.isAllDay == true)
        #expect(range.day(containing: nz(2027, 4, 30))?.isAllDay == true)
        #expect(range.day(containing: nz(2027, 5, 1))?.isClosed == true)

        let days = OpeningHours("Mo-Su 08:00-21:00; Dec 17-21 08:00-22:00; Dec 22-23 08:00-23:00; Dec 25,Dec 26: off")
        #expect(days.week.map(describe) == .some(all("08:00-21:00")))
        #expect(days.day(containing: nz(2026, 12, 19))?.spans == [480...1320])
        #expect(days.day(containing: nz(2026, 12, 23))?.spans == [480...1380])
        #expect(days.day(containing: nz(2026, 12, 26))?.isClosed == true)
    }
}

@Suite("Opening hours status")
struct OpeningHoursStatusTests {
    private func status(_ raw: String, _ date: Date) -> OpenStatus {
        OpeningHours(raw).status(at: date)
    }

    @Test func `open and closed on a weekday schedule`() {
        let raw = "Mo-Fr 07:00-21:00"
        // Tuesday 15 December 2026.
        #expect(status(raw, nz(2026, 12, 15, 10)) == .open(closesAt: nz(2026, 12, 15, 21)))
        #expect(status(raw, nz(2026, 12, 15, 7)) == .open(closesAt: nz(2026, 12, 15, 21)))
        #expect(status(raw, nz(2026, 12, 15, 6, 59)) == .closed(opensAt: nz(2026, 12, 15, 7)))
        #expect(status(raw, nz(2026, 12, 15, 21)) == .closed(opensAt: nz(2026, 12, 16, 7)))
        #expect(status(raw, nz(2026, 12, 15, 22)) == .closed(opensAt: nz(2026, 12, 16, 7)))
        // Friday night: next opening is Monday.
        #expect(status(raw, nz(2026, 12, 18, 22)) == .closed(opensAt: nz(2026, 12, 21, 7)))
        #expect(status(raw, nz(2026, 12, 19, 12)) == .closed(opensAt: nz(2026, 12, 21, 7)))
    }

    @Test func `spans past midnight`() {
        let raw = "Fr,Sa 18:00-02:00"
        // Saturday 19 December, 1 am: still open from Friday night.
        #expect(status(raw, nz(2026, 12, 19, 1)) == .open(closesAt: nz(2026, 12, 19, 2)))
        #expect(status(raw, nz(2026, 12, 19, 3)) == .closed(opensAt: nz(2026, 12, 19, 18)))
        #expect(status(raw, nz(2026, 12, 19, 23)) == .open(closesAt: nz(2026, 12, 20, 2)))
        #expect(status(raw, nz(2026, 12, 20, 1, 30)) == .open(closesAt: nz(2026, 12, 20, 2)))
        // Sunday morning: next opening is Friday.
        #expect(status(raw, nz(2026, 12, 20, 3)) == .closed(opensAt: nz(2026, 12, 25, 18)))
    }

    @Test func `closing at midnight and continuous opening across days`() {
        #expect(status("Mo-Su 06:00-24:00", nz(2026, 12, 15, 23, 30)) == .open(closesAt: nz(2026, 12, 16, 0)))
        #expect(status("Mo-Su 06:00-24:00", nz(2026, 12, 16, 0, 30)) == .closed(opensAt: nz(2026, 12, 16, 6)))
        let raw = "Mo-Th 00:00-24:00; Fr 00:00-20:00; Sa 08:00-20:00; Su 08:00-24:00"
        #expect(status(raw, nz(2026, 12, 15, 10)) == .open(closesAt: nz(2026, 12, 18, 20)))
        #expect(status(raw, nz(2026, 12, 20, 9)) == .open(closesAt: nz(2026, 12, 25, 20)))
        #expect(status(raw, nz(2026, 12, 18, 21)) == .closed(opensAt: nz(2026, 12, 19, 8)))
        // Overnight span joined to the next day's opening.
        #expect(status("Mo-Su 09:30-08:30", nz(2026, 12, 15, 9)) == .closed(opensAt: nz(2026, 12, 15, 9, 30)))
        #expect(status("Mo-Su 09:30-08:30", nz(2026, 12, 15, 9, 45)) == .open(closesAt: nz(2026, 12, 16, 8, 30)))
    }

    @Test func `always open, always closed and open ended`() {
        #expect(status("24/7", nz(2026, 12, 15)) == .alwaysOpen)
        #expect(status("Mo-Su 00:00-24:00", nz(2026, 12, 15)) == .alwaysOpen)
        #expect(status("closed", nz(2026, 12, 15)) == .closed(opensAt: nil))
        #expect(status("08:00+", nz(2026, 12, 15, 9)) == .open(closesAt: nil))
        #expect(status("08:00+", nz(2026, 12, 15, 7)) == .closed(opensAt: nz(2026, 12, 15, 8)))
        #expect(status("24/7; Dec 25 off", nz(2026, 12, 24, 10)) == .open(closesAt: nz(2026, 12, 25, 0)))
        #expect(status("24/7; Dec 25 off", nz(2026, 12, 25, 10)) == .closed(opensAt: nz(2026, 12, 26, 0)))
    }

    @Test func `unknown days make the status unknown, never guessed`() {
        let raw = "Mo-Fr 08:00-17:00; Sa sunrise-sunset"
        #expect(status(raw, nz(2026, 12, 19, 10)) == .unknown)
        // Friday evening: closed now, and Saturday's opening cannot be worked out.
        #expect(status(raw, nz(2026, 12, 18, 18)) == .closed(opensAt: nil))
        #expect(status(raw, nz(2026, 12, 18, 10)) == .open(closesAt: nz(2026, 12, 18, 17)))
        // Open into an unknown day: closing time unknown.
        #expect(status("Mo-Fr 08:00-24:00; Sa unknown", nz(2026, 12, 18, 23)) == .open(closesAt: nil))
    }

    @Test func `seasonal and holiday dates`() {
        let seasonal = "Oct-Mar: 07:00-21:00; Apr-Sep: 07:00-19:00"
        #expect(status(seasonal, nz(2026, 12, 15, 20)) == .open(closesAt: nz(2026, 12, 15, 21)))
        #expect(status(seasonal, nz(2026, 6, 15, 20)) == .closed(opensAt: nz(2026, 6, 16, 7)))
        // A camp open only October to May, asked in July: opens on 1 October, months away.
        #expect(status("Oct-May", nz(2026, 7, 10)) == .closed(opensAt: nz(2026, 10, 1, 0)))
        #expect(status("Oct-May", nz(2026, 12, 15)) == .open(closesAt: nz(2027, 6, 1, 0)))
        #expect(status("Mo-Su 09:00-16:00; Dec 25 off", nz(2026, 12, 25, 10)) == .closed(opensAt: nz(2026, 12, 26, 9)))
        #expect(status("Mo-Su 09:00-16:00; Dec 25 off", nz(2026, 12, 24, 17)) == .closed(opensAt: nz(2026, 12, 26, 9)))
    }

    @Test func `daylight saving start: 2 am becomes 3 am on 27 September 2026`() {
        // Saturday 26 September, 11 pm NZST (UTC+12).
        let lateSaturday = iso("2026-09-26T11:00:00Z")
        // Sunday opens at 06:00 NZDT (UTC+13).
        #expect(status("Mo-Su 06:00-22:00", lateSaturday) == .closed(opensAt: iso("2026-09-26T17:00:00Z")))
        // A Saturday night span to 02:00 ends when the clocks jump, 02:00 NZST = 03:00 NZDT.
        #expect(status("Fr,Sa 18:00-02:00", lateSaturday) == .open(closesAt: iso("2026-09-26T14:00:00Z")))
        // Opening inside the gap moves to 03:00 NZDT.
        #expect(status("Su 02:30-10:00", iso("2026-09-26T12:00:00Z")) == .closed(opensAt: iso("2026-09-26T14:00:00Z")))
    }

    @Test func `daylight saving end: 3 am becomes 2 am on 5 April 2026`() {
        // Saturday 4 April, 11 pm NZDT (UTC+13).
        let lateSaturday = iso("2026-04-04T10:00:00Z")
        // Sunday 06:00 NZST (UTC+12) is 8 hours later, not 7.
        let opens = iso("2026-04-04T18:00:00Z")
        #expect(status("Mo-Su 06:00-22:00", lateSaturday) == .closed(opensAt: opens))
        #expect(opens.timeIntervalSince(lateSaturday) == 8 * 3600)
        #expect(status("Mo-Su 06:00-22:00", iso("2026-04-05T09:00:00Z")) == .open(closesAt: iso("2026-04-05T10:00:00Z")))
    }

    @Test func `status follows the calendar it is given`() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let hours = OpeningHours("Mo-Fr 09:00-17:00")
        // Tuesday 15 December 2026, 10:00 UTC (11 pm in NZ).
        let date = iso("2026-12-15T10:00:00Z")
        #expect(hours.status(at: date, calendar: utc) == .open(closesAt: iso("2026-12-15T17:00:00Z")))
        #expect(hours.status(at: date) == .closed(opensAt: nz(2026, 12, 16, 9)))
    }

    @Test func `closes within`() {
        let hours = OpeningHours("Mo-Fr 07:00-21:00")
        let date = nz(2026, 12, 15, 20, 40)
        #expect(hours.closesWithin(30, of: date))
        #expect(hours.closesWithin(20, of: date))
        #expect(!hours.closesWithin(15, of: date))
        #expect(!hours.closesWithin(30, of: nz(2026, 12, 15, 22)))
        #expect(hours.status(at: date).tone(at: date) == .closingSoon)
        #expect(hours.status(at: nz(2026, 12, 15, 12)).tone(at: nz(2026, 12, 15, 12)) == .open)
        #expect(OpenStatus.alwaysOpen.tone(at: date) == .open)
        #expect(OpenStatus.unknown.tone(at: date) == .unknown)
        #expect(OpenStatus.closed(opensAt: nil).tone(at: date) == .closed)
        #expect(OpenStatus.closed(opensAt: nz(2026, 12, 16, 7)).opens(within: 60, of: nz(2026, 12, 16, 6, 30)))
    }

    @Test func `place status helpers`() {
        let date = nz(2026, 12, 15, 23)
        let snap = makePlace("g", .gym, lat: -41, lon: 174, hours: "Mo-Fr 09:00-17:00", gym: GymInfo(chain: .snap, access24h: true))
        #expect(snap.openStatus(at: date) == .closed(opensAt: nz(2026, 12, 16, 9)))
        #expect(snap.memberStatus(at: date) == .alwaysOpen)
        #expect(snap.usableStatus(at: date) == .alwaysOpen)
        let shop = makePlace("s", .supermarket, lat: -41, lon: 174, hours: "Mo-Su 07:00-22:00")
        #expect(shop.usableStatus(at: date) == .closed(opensAt: nz(2026, 12, 16, 7)))
        #expect(makePlace("x", .toilet, lat: -41, lon: 174).openStatus(at: date) == .unknown)
        #expect(shop.openingHours?.isRecognized == true)
    }

    @Test func `a camp's office hours never close the camp, but a closed season does`() {
        let office = makePlace("c", .camp, lat: -43.86, lon: 169.05, hours: "Mo-Su 08:00-20:00")
        #expect(office.usableStatus(at: nz(2026, 12, 15, 21)) == .unknown)
        #expect(office.usableStatus(at: nz(2026, 12, 15, 12)) == .unknown)
        let weekdays = makePlace("w", .camp, lat: -43.86, lon: 169.05, hours: "Mo-Fr 09:00-17:00")
        #expect(weekdays.usableStatus(at: nz(2026, 12, 18, 18)) == .unknown) // Friday evening
        let season = makePlace("s", .camp, lat: -43.86, lon: 169.05, hours: "Oct 01-May 30: open; May 31-Sep 30: off")
        #expect(season.usableStatus(at: nz(2026, 12, 15, 21)) == .unknown)
        #expect(season.usableStatus(at: nz(2026, 7, 1, 12)).isOpen == false)
    }
}

@Suite("Opening hours on real NZ data")
struct OpeningHoursRealDataTests {
    struct Entry: Decodable { let value: String; let count: Int }
    struct Fixture: Decodable { let values: [Entry] }

    private func load() throws -> [Entry] {
        try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: fixtureURL("nz_opening_hours.json"))).values
    }

    @Test func `coverage of the hours shipped in places json is high`() throws {
        let entries = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: fixtureURL("shipped_hours.json"))).values
        let missed = entries.filter { !OpeningHours($0.value).isRecognized }
        let share = 1 - Double(missed.count) / Double(entries.count)
        print("shipped hours coverage: \(entries.count - missed.count)/\(entries.count) distinct (\(String(format: "%.1f", share * 100))%). Unknown: \(missed.map(\.value))")
        #expect(share >= 0.97)
    }

    @Test func `coverage of distinct real strings is high`() throws {
        let entries = try load()
        #expect(entries.count > 300)
        let recognized = entries.filter { OpeningHours($0.value).isRecognized }
        let distinctShare = Double(recognized.count) / Double(entries.count)
        let weightedShare = Double(recognized.reduce(0) { $0 + $1.count }) / Double(entries.reduce(0) { $0 + $1.count })
        let missed = entries.filter { !OpeningHours($0.value).isRecognized }.map(\.value)
        print("opening_hours coverage: \(recognized.count)/\(entries.count) distinct (\(String(format: "%.1f", distinctShare * 100))%), \(String(format: "%.2f", weightedShare * 100))% of tagged places. Unknown: \(missed)")
        #expect(distinctShare >= 0.97)
        #expect(weightedShare >= 0.99)
    }

    @Test func `every real string evaluates without surprises across a year`() throws {
        let entries = try load()
        var rng = SplitMix64(seed: 0x0B5E_55ED)
        let start = nz(2026, 1, 1).timeIntervalSince1970
        let end = nz(2027, 12, 31).timeIntervalSince1970
        for entry in entries {
            let hours = OpeningHours(entry.value)
            if let week = hours.week {
                #expect(week.count == 7)
                #expect(week.map(\.weekday) == Array(1...7))
                for day in week {
                    for span in day.spans {
                        #expect(span.lowerBound >= 0 && span.lowerBound < 1440 && span.upperBound <= 2880)
                    }
                }
            }
            // Consistency property: the reported change times are where the status changes.
            for _ in 0..<12 {
                let date = Date(timeIntervalSince1970: Double.random(in: start...end, using: &rng).rounded())
                switch hours.status(at: date) {
                case .open(let closesAt?):
                    #expect(closesAt > date, "\(entry.value) at \(date)")
                    #expect(hours.status(at: closesAt.addingTimeInterval(-1)).isOpen == true, "\(entry.value) at \(date)")
                    #expect(hours.status(at: closesAt).isOpen != true, "\(entry.value) at \(date)")
                case .closed(let opensAt?):
                    #expect(opensAt > date, "\(entry.value) at \(date)")
                    #expect(hours.status(at: opensAt).isOpen == true, "\(entry.value) at \(date)")
                    #expect(hours.status(at: max(date, opensAt.addingTimeInterval(-1))).isOpen == false, "\(entry.value) at \(date)")
                case .alwaysOpen:
                    #expect(hours.isAlwaysOpen)
                case .unknown:
                    #expect(!hours.isRecognized || hours.week(containing: date)?.contains(where: \.isUnknown) == true)
                case .open(nil), .closed(nil):
                    break
                }
            }
        }
    }

    @Test func `random token soup never crashes`() {
        let tokens = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su", "PH", "SH", "-", ",", ";", ":", " ", "+", "||",
                      "08:00", "24:00", "00:00", "17:30", "26:00", "off", "closed", "open", "unknown", "\"", "Dec",
                      "25", "Oct", "sunrise", "sunset", "(", ")", "[1]", "24/7", "week", "2026", "9", "99:99", "é"]
        var rng = SplitMix64(seed: 0xF0F0)
        for _ in 0..<3_000 {
            let n = Int.random(in: 0...12, using: &rng)
            let raw = (0..<n).map { _ in tokens[Int.random(in: 0..<tokens.count, using: &rng)] }.joined()
            let hours = OpeningHours(raw)
            _ = hours.status(at: nz(2026, 12, 15, 10))
            _ = hours.week(containing: nz(2026, 12, 15))
        }
    }
}

import Foundation
import Testing
@testable import SallyCore

/// Expected values are computed independently of SallyCore's NOAA equations, with the US
/// Naval Observatory "Almanac for Computers" (1990) sunrise and sunset algorithm as published
/// at https://edwilliams.org/sunrise_sunset_algorithm.htm (zenith 90 degrees 50 minutes for
/// sunrise and sunset, 96 degrees for civil dusk), converted to Pacific/Auckland time with
/// the IANA time zone database (Python zoneinfo). The two methods differ by up to about a
/// minute, so the tolerance is two minutes.
@Suite("Sun times")
struct SunTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let place: String
        let lat: Double
        let lon: Double
        let date: (Int, Int, Int)
        /// ISO 8601 with offset.
        let sunrise: String
        let sunset: String
        let dusk: String
        var testDescription: String { "\(place) \(date.0)-\(date.1)-\(date.2)" }
    }

    static let wellington = (-41.2865, 174.7762)
    static let queenstown = (-45.0312, 168.6626)
    static let auckland = (-36.8485, 174.7633)

    static let cases: [Case] = [
        // Summer solstice.
        Case(place: "Wellington", lat: wellington.0, lon: wellington.1, date: (2026, 12, 21),
             sunrise: "2026-12-21T05:43:46+13:00", sunset: "2026-12-21T20:53:31+13:00", dusk: "2026-12-21T21:27:24+13:00"),
        Case(place: "Queenstown", lat: queenstown.0, lon: queenstown.1, date: (2026, 12, 21),
             sunrise: "2026-12-21T05:54:22+13:00", sunset: "2026-12-21T21:31:51+13:00", dusk: "2026-12-21T22:09:20+13:00"),
        // Winter solstice.
        Case(place: "Wellington", lat: wellington.0, lon: wellington.1, date: (2026, 6, 21),
             sunrise: "2026-06-21T07:46:42+12:00", sunset: "2026-06-21T16:58:12+12:00", dusk: "2026-06-21T17:29:32+12:00"),
        Case(place: "Queenstown", lat: queenstown.0, lon: queenstown.1, date: (2026, 6, 21),
             sunrise: "2026-06-21T08:24:05+12:00", sunset: "2026-06-21T17:09:44+12:00", dusk: "2026-06-21T17:43:38+12:00"),
        // Equinoxes.
        Case(place: "Wellington", lat: wellington.0, lon: wellington.1, date: (2026, 3, 20),
             sunrise: "2026-03-20T07:22:40+13:00", sunset: "2026-03-20T19:33:58+13:00", dusk: "2026-03-20T20:01:31+13:00"),
        Case(place: "Queenstown", lat: queenstown.0, lon: queenstown.1, date: (2026, 9, 23),
             sunrise: "2026-09-23T06:34:15+12:00", sunset: "2026-09-23T18:42:28+12:00", dusk: "2026-09-23T19:11:46+12:00"),
        Case(place: "Auckland", lat: auckland.0, lon: auckland.1, date: (2026, 9, 23),
             sunrise: "2026-09-23T06:10:12+12:00", sunset: "2026-09-23T18:17:32+12:00", dusk: "2026-09-23T18:43:23+12:00"),
        // Daylight saving change days.
        Case(place: "Wellington", lat: wellington.0, lon: wellington.1, date: (2026, 9, 27),
             sunrise: "2026-09-27T07:03:08+13:00", sunset: "2026-09-27T19:21:49+13:00", dusk: "2026-09-27T19:49:27+13:00"),
        Case(place: "Queenstown", lat: queenstown.0, lon: queenstown.1, date: (2026, 4, 5),
             sunrise: "2026-04-05T07:06:55+12:00", sunset: "2026-04-05T18:28:57+12:00", dusk: "2026-04-05T18:58:19+12:00"),
        // New Year's Day, the day after the UTC date is still 31 December.
        Case(place: "Auckland", lat: auckland.0, lon: auckland.1, date: (2027, 1, 1),
             sunrise: "2027-01-01T06:04:56+13:00", sunset: "2027-01-01T20:43:29+13:00", dusk: "2027-01-01T21:14:04+13:00"),
    ]

    @Test(arguments: cases)
    func `matches independent almanac values within two minutes`(c: Case) throws {
        let date = nz(c.date.0, c.date.1, c.date.2, 9)
        let times = try #require(Sun.times(on: date, at: Coordinate(lat: c.lat, lon: c.lon)))
        let tolerance: TimeInterval = 120
        #expect(abs(times.sunrise.timeIntervalSince(iso(c.sunrise))) <= tolerance, "sunrise \(times.sunrise)")
        #expect(abs(times.sunset.timeIntervalSince(iso(c.sunset))) <= tolerance, "sunset \(times.sunset)")
        #expect(abs(times.dusk.timeIntervalSince(iso(c.dusk))) <= tolerance, "dusk \(times.dusk)")
    }

    @Test(arguments: [(0, 5), (0, 30), (6, 0), (12, 0), (18, 0), (23, 59)])
    func `any moment of the local day gives that day's times`(hour: Int, minute: Int) throws {
        // 00:05 on 1 January 2027 in Auckland is still 31 December in UTC.
        let coordinate = Coordinate(lat: Self.auckland.0, lon: Self.auckland.1)
        let times = try #require(Sun.times(on: nz(2027, 1, 1, hour, minute), at: coordinate))
        let calendar = Calendar.newZealand
        for event in [times.sunrise, times.sunset, times.dusk] {
            let c = calendar.dateComponents([.year, .month, .day], from: event)
            #expect(c.year == 2027 && c.month == 1 && c.day == 1)
        }
        #expect(times.sunrise < times.sunset && times.sunset < times.dusk)
    }

    @Test func `local day follows the calendar passed in`() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        // 2026-12-31T23:00Z is 1 January in NZ but 31 December in UTC.
        let instant = iso("2026-12-31T23:00:00Z")
        let coordinate = Coordinate(lat: Self.wellington.0, lon: Self.wellington.1)
        let nzTimes = try #require(Sun.times(on: instant, at: coordinate))
        let utcTimes = try #require(Sun.times(on: instant, at: coordinate, calendar: utc))
        // Wellington's local noon falls near 00:20 UTC, so the "UTC day" of 31 December holds
        // the solar day that is 31 December in NZ.
        let diff = nzTimes.sunset.timeIntervalSince(utcTimes.sunset)
        #expect(abs(diff - 86_400) < 300)
    }

    @Test func `polar night and polar day give nil`() {
        #expect(Sun.times(on: nz(2026, 6, 21), at: Coordinate(lat: 85, lon: 0)) == nil)
        #expect(Sun.times(on: nz(2026, 12, 21), at: Coordinate(lat: -85, lon: 0)) == nil)
        #expect(Sun.times(on: nz(2026, 12, 21), at: Coordinate(lat: .nan, lon: 0)) == nil)
    }

    @Test func `daylight helpers and dawn`() throws {
        let coordinate = Coordinate(lat: Self.wellington.0, lon: Self.wellington.1)
        let times = try #require(Sun.times(on: nz(2026, 12, 21), at: coordinate))
        #expect(abs(times.daylight - (15 * 3600 + 10 * 60)) < 300)
        #expect(times.daylightFraction(at: times.sunrise) == 0)
        #expect(times.daylightFraction(at: times.sunset.addingTimeInterval(3600)) == 1)
        #expect(times.isDaylight(at: nz(2026, 12, 21, 12)))
        #expect(!times.isDaylight(at: nz(2026, 12, 21, 22)))
        let dawn = try #require(Sun.dawn(on: nz(2026, 12, 21), at: coordinate))
        #expect(dawn < times.sunrise && times.sunrise.timeIntervalSince(dawn) < 45 * 60)
    }
}

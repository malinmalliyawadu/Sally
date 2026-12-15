import Foundation
import Testing
@testable import SallyCore

/// Angle between two directions in the sky, in degrees.
private func separation(_ az1: Double, _ alt1: Double, _ az2: Double, _ alt2: Double) -> Double {
    func r(_ d: Double) -> Double { d * .pi / 180 }
    let c = sin(r(alt1)) * sin(r(alt2)) + cos(r(alt1)) * cos(r(alt2)) * cos(r(az1 - az2))
    return acos(min(1, max(-1, c))) * 180 / .pi
}

/// Smallest difference between two compass bearings.
private func bearingGap(_ a: Double, _ b: Double) -> Double {
    let d = abs(a - b).truncatingRemainder(dividingBy: 360)
    return min(d, 360 - d)
}

private let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
private let invercargill = Coordinate(lat: -46.4132, lon: 168.3538)

/// Expected values come from geometry, not from SallyCore's equations: at solar noon the sun
/// stands 90 - |latitude - declination| above the northern horizon, with the declination
/// -23.44 at the December solstice, +23.44 at the June solstice and near 0 at an equinox.
/// At sunrise the sun's azimuth satisfies cos A = sin(declination) / cos(latitude) (for the
/// geometric horizon; the 0.83 degree dip moves it by under a degree at these latitudes).
@Suite("Sun position")
struct SunPositionTests {
    struct Noon: CustomTestStringConvertible, Sendable {
        let place: String
        let coordinate: Coordinate
        let date: (Int, Int, Int)
        let declination: Double
        let tolerance: Double
        var testDescription: String { "\(place) \(date.0)-\(date.1)-\(date.2)" }
    }

    static let noons: [Noon] = [
        Noon(place: "Wellington", coordinate: wellington, date: (2026, 12, 21), declination: -23.44, tolerance: 0.1),
        Noon(place: "Invercargill", coordinate: invercargill, date: (2026, 12, 21), declination: -23.44, tolerance: 0.1),
        Noon(place: "Wellington", coordinate: wellington, date: (2026, 6, 21), declination: 23.44, tolerance: 0.1),
        Noon(place: "Invercargill", coordinate: invercargill, date: (2026, 6, 21), declination: 23.44, tolerance: 0.1),
        // Equinoxes: the declination is within half a degree of zero all day.
        Noon(place: "Wellington", coordinate: wellington, date: (2026, 3, 20), declination: 0, tolerance: 0.5),
        Noon(place: "Invercargill", coordinate: invercargill, date: (2026, 9, 23), declination: 0, tolerance: 0.5),
    ]

    @Test(arguments: noons)
    func `midday sun stands due north at the geometric height`(c: Noon) throws {
        let noon = try #require(Sun.solarNoon(near: nz(c.date.0, c.date.1, c.date.2, 13), lon: c.coordinate.lon))
        let p = Sun.position(at: c.coordinate, on: noon)
        #expect(abs(p.altitude - (90 - abs(c.coordinate.lat - c.declination))) < c.tolerance)
        #expect(bearingGap(p.azimuth, 0) < 0.5, "azimuth \(p.azimuth)")
        // And it is the highest the sun gets that day.
        for offset in [-1800.0, 1800] {
            #expect(Sun.position(at: c.coordinate, on: noon.addingTimeInterval(offset)).altitude < p.altitude)
        }
    }

    @Test func `the sun rises south of east in December and north of east in June`() throws {
        for (date, declination) in [(nz(2026, 12, 21), -23.44), (nz(2026, 6, 21), 23.44)] {
            let times = try #require(Sun.times(on: date, at: wellington))
            let rise = Sun.position(at: wellington, on: times.sunrise)
            let set = Sun.position(at: wellington, on: times.sunset)
            let expected = acos(sin(declination * .pi / 180) / cos(wellington.lat * .pi / 180)) * 180 / .pi
            #expect(abs(rise.azimuth - expected) < 1.5, "sunrise azimuth \(rise.azimuth), expected \(expected)")
            #expect(abs(set.azimuth - (360 - expected)) < 1.5, "sunset azimuth \(set.azimuth)")
        }
    }

    @Test(arguments: [(2026, 12, 21), (2026, 6, 21), (2026, 3, 20), (2027, 1, 1)])
    func `altitude is -0.83 at sunrise and sunset and -6 at dusk`(date: (Int, Int, Int)) throws {
        for coordinate in [wellington, invercargill, Coordinate(lat: -34.4285, lon: 172.6806)] {
            let times = try #require(Sun.times(on: nz(date.0, date.1, date.2), at: coordinate))
            #expect(abs(Sun.position(at: coordinate, on: times.sunrise).altitude + 0.833) < 0.05)
            #expect(abs(Sun.position(at: coordinate, on: times.sunset).altitude + 0.833) < 0.05)
            #expect(abs(Sun.position(at: coordinate, on: times.dusk).altitude + 6) < 0.05)
            let dawn = try #require(Sun.dawn(on: nz(date.0, date.1, date.2), at: coordinate))
            #expect(abs(Sun.position(at: coordinate, on: dawn).altitude + 6) < 0.05)
            #expect(Sun.position(at: coordinate, on: times.sunrise.addingTimeInterval(600)).isUp)
            #expect(!Sun.position(at: coordinate, on: times.sunset.addingTimeInterval(600)).isUp)
        }
    }

    @Test func `azimuth sweeps east, north, west through a day`() throws {
        let times = try #require(Sun.times(on: nz(2026, 12, 15), at: wellington))
        let morning = Sun.position(at: wellington, on: times.sunrise.addingTimeInterval(3 * 3600))
        let evening = Sun.position(at: wellington, on: times.sunset.addingTimeInterval(-3 * 3600))
        #expect(morning.azimuth > 30 && morning.azimuth < 120)
        #expect(evening.azimuth > 240 && evening.azimuth < 330)
    }
}

/// Moon checks against events that pin the moon's place independently: at the greatest point
/// of a total or hybrid solar eclipse the moon covers the sun as seen from that spot
/// (published by NASA's eclipse site), and at the greatest point of a total lunar eclipse the
/// moon is full and opposite the sun.
@Suite("Moon")
struct MoonTests {
    struct SolarEclipse: CustomTestStringConvertible, Sendable {
        let utc: String
        let coordinate: Coordinate
        var testDescription: String { utc }
    }

    static let solarEclipses: [SolarEclipse] = [
        SolarEclipse(utc: "2024-04-08T18:17:16Z", coordinate: Coordinate(lat: 25.29, lon: -104.13)),
        SolarEclipse(utc: "2017-08-21T18:25:32Z", coordinate: Coordinate(lat: 36.97, lon: -87.67)),
        SolarEclipse(utc: "2023-04-20T04:16:49Z", coordinate: Coordinate(lat: -9.60, lon: 125.80)),
    ]

    @Test(arguments: solarEclipses)
    func `the moon covers the sun at a total solar eclipse`(e: SolarEclipse) {
        let date = iso(e.utc)
        let sun = Sun.position(at: e.coordinate, on: date)
        let moon = Moon.position(at: e.coordinate, on: date)
        let gap = separation(sun.azimuth, sun.altitude, moon.azimuth, moon.altitude)
        #expect(gap < 0.6, "moon is \(gap) degrees from the sun")
        let phase = Moon.phase(on: date)
        #expect(phase.illumination < 0.01)
        #expect(phase.name == .newMoon)
    }

    @Test(arguments: ["2025-03-14T06:58:00Z", "2022-11-08T10:59:00Z", "2025-09-07T18:11:00Z"])
    func `the moon is full and opposite the sun at a total lunar eclipse`(utc: String) {
        let date = iso(utc)
        let phase = Moon.phase(on: date)
        #expect(phase.illumination > 0.99)
        #expect(phase.name == .fullMoon)
        #expect(abs(phase.cycle - 0.5) < 0.01)
        for place in [wellington, invercargill] {
            let sun = Sun.position(at: place, on: date)
            let moon = Moon.position(at: place, on: date)
            // Opposite the sun, less the up to 1 degree of parallax and the shadow's offset.
            let gap = separation(sun.azimuth, sun.altitude, moon.azimuth, moon.altitude)
            #expect(gap > 178, "moon is \(gap) degrees from the sun")
        }
    }

    @Test func `phase names follow the cycle`() {
        // First quarter 2024-04-15 19:13 UTC, last quarter 2024-05-01 11:27 UTC.
        let first = Moon.phase(on: iso("2024-04-15T19:13:00Z"))
        #expect(abs(first.cycle - 0.25) < 0.01)
        #expect(first.name == .firstQuarter)
        #expect(first.isWaxing)
        #expect(abs(first.illumination - 0.5) < 0.03)
        let last = Moon.phase(on: iso("2024-05-01T11:27:00Z"))
        #expect(abs(last.cycle - 0.75) < 0.01)
        #expect(last.name == .lastQuarter)
        #expect(!last.isWaxing)
        #expect(MoonPhase(illumination: 0.2, cycle: 0.1).name == .waxingCrescent)
        #expect(MoonPhase(illumination: 0.8, cycle: 0.62).name == .waningGibbous)
        #expect(MoonPhase(illumination: 0, cycle: 0.99).name == .newMoon)
        #expect(MoonPhase.Name.waningCrescent.displayName == "Waning crescent")
    }

    @Test func `the moon is between 356,000 and 407,000 km away`() {
        var date = iso("2026-01-01T00:00:00Z")
        for _ in 0..<60 {
            let d = Moon.position(at: wellington, on: date).distanceKm
            #expect(d > 355_000 && d < 408_000)
            date.addTimeInterval(86_400 / 2)
        }
    }
}

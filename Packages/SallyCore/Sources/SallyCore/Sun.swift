import Foundation

// MARK: - Sun

public struct SunTimes: Hashable, Sendable {
    public let sunrise: Date
    public let sunset: Date
    /// End of civil twilight: when it is properly dark.
    public let dusk: Date

    public init(sunrise: Date, sunset: Date, dusk: Date) {
        self.sunrise = sunrise
        self.sunset = sunset
        self.dusk = dusk
    }

    /// Length of daylight, sunrise to sunset.
    public var daylight: TimeInterval { sunset.timeIntervalSince(sunrise) }

    /// Where `date` sits between sunrise (0) and sunset (1), clamped. For a daylight bar.
    public func daylightFraction(at date: Date) -> Double {
        guard daylight > 0 else { return 0 }
        return min(1, max(0, date.timeIntervalSince(sunrise) / daylight))
    }

    /// Whether `date` is between sunrise and sunset.
    public func isDaylight(at date: Date) -> Bool { date >= sunrise && date < sunset }
}

public enum Sun {
    /// Sun zenith angle at sunrise and sunset: 90 degrees plus 50 arc minutes for refraction
    /// and the sun's radius.
    static let officialZenith = 90.833
    /// Sun zenith angle at the end of civil twilight: 6 degrees below the horizon.
    static let civilZenith = 96.0

    /// Sunrise, sunset and civil dusk for the local day containing `date` at a coordinate.
    /// Nil in polar day or night, which never happens in New Zealand.
    ///
    /// Uses the NOAA solar position equations (the NOAA Global Monitoring Laboratory solar
    /// calculator spreadsheet, after Meeus, "Astronomical Algorithms"), evaluated at each
    /// event's own time with one refinement pass. Accurate to about a minute at NZ latitudes.
    /// "The local day" is the day in `calendar`'s time zone, so at 00:30 on 1 January in
    /// Auckland (11:30 on 31 December UTC) the answer is for 1 January.
    public static func times(on date: Date, at coordinate: Coordinate, calendar: Calendar = .newZealand) -> SunTimes? {
        guard coordinate.lat.isFinite, coordinate.lon.isFinite, abs(coordinate.lat) <= 90,
              let localNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date)
        else { return nil }
        guard let noon = solarNoon(near: localNoon, lon: coordinate.lon),
              let rise = event(near: noon, coordinate: coordinate, zenith: officialZenith, rising: true),
              let set = event(near: noon, coordinate: coordinate, zenith: officialZenith, rising: false),
              let dusk = event(near: noon, coordinate: coordinate, zenith: civilZenith, rising: false)
        else { return nil }
        return SunTimes(sunrise: rise, sunset: set, dusk: dusk)
    }

    /// Civil dawn (start of civil twilight) for the local day containing `date`.
    public static func dawn(on date: Date, at coordinate: Coordinate, calendar: Calendar = .newZealand) -> Date? {
        guard let localNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date),
              let noon = solarNoon(near: localNoon, lon: coordinate.lon) else { return nil }
        return event(near: noon, coordinate: coordinate, zenith: civilZenith, rising: true)
    }

    /// Solar noon (the sun's transit) nearest to `instant`.
    public static func solarNoon(near instant: Date, lon: Double) -> Date? {
        guard lon.isFinite else { return nil }
        var noon = instant
        // Two passes: the equation of time barely changes in a day.
        for _ in 0..<2 {
            let p = SolarPosition(at: noon)
            let targetUTCMinutes = 720 - 4 * lon - p.equationOfTimeMinutes
            noon = nearest(utcMinutesOfDay: targetUTCMinutes, to: noon)
        }
        return noon
    }

    /// The rising or setting event at `zenith` on the day of the transit `noon`.
    private static func event(near noon: Date, coordinate: Coordinate, zenith: Double, rising: Bool) -> Date? {
        var estimate = noon
        // First pass uses the sun's position at noon; the next ones at the estimate itself.
        for _ in 0..<3 {
            let p = SolarPosition(at: estimate)
            guard let ha = hourAngleDegrees(lat: coordinate.lat, declination: p.declinationDegrees, zenith: zenith) else {
                return nil
            }
            let transitUTCMinutes = 720 - 4 * coordinate.lon - p.equationOfTimeMinutes
            let transit = nearest(utcMinutesOfDay: transitUTCMinutes, to: noon)
            estimate = transit.addingTimeInterval((rising ? -1 : 1) * 4 * ha * 60)
        }
        return estimate
    }

    private static func hourAngleDegrees(lat: Double, declination: Double, zenith: Double) -> Double? {
        let phi = lat * .pi / 180
        let delta = declination * .pi / 180
        let cosH = cos(zenith * .pi / 180) / (cos(phi) * cos(delta)) - tan(phi) * tan(delta)
        guard cosH.isFinite, cosH >= -1, cosH <= 1 else { return nil }
        return acos(cosH) * 180 / .pi
    }

    /// The instant whose UTC time of day is `minutes` (any real number, wrapped into a day)
    /// nearest to `reference`.
    private static func nearest(utcMinutesOfDay minutes: Double, to reference: Date) -> Date {
        let t = reference.timeIntervalSince1970
        let dayStart = (t / 86_400).rounded(.down) * 86_400
        var candidate = dayStart + minutes * 60
        while candidate - t > 43_200 { candidate -= 86_400 }
        while t - candidate > 43_200 { candidate += 86_400 }
        return Date(timeIntervalSince1970: candidate)
    }
}

// MARK: - Where the sun is

/// Where the sun is in the sky from a place on the ground, in degrees.
public struct SunPosition: Hashable, Sendable {
    /// Compass direction from true north, clockwise, 0 to 360. In New Zealand the midday sun
    /// is due north (0).
    public let azimuth: Double
    /// Height of the sun's centre above the horizon, geometric (no refraction). Negative
    /// below the horizon; about -0.83 at sunrise and sunset as `Sun.times` defines them,
    /// -6 at civil dawn and dusk.
    public let altitude: Double

    public init(azimuth: Double, altitude: Double) {
        self.azimuth = azimuth
        self.altitude = altitude
    }

    /// True while any part of the sun is above the horizon (refraction included).
    public var isUp: Bool { altitude > -(Sun.officialZenith - 90) }
}

public extension Sun {
    /// The sun's azimuth and altitude at an instant, seen from a coordinate.
    ///
    /// The same NOAA equations as `times(on:at:calendar:)` (declination, equation of time,
    /// then the hour angle), so the two always agree: at `times(...).sunrise` the altitude is
    /// -0.83 degrees. Good to about a tenth of a degree.
    static func position(at coordinate: Coordinate, on date: Date) -> SunPosition {
        let p = SolarPosition(at: date)
        let utcMinutes = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) / 60
        let trueSolarMinutes = utcMinutes + p.equationOfTimeMinutes + 4 * coordinate.lon
        let hourAngle = trueSolarMinutes / 4 - 180
        let sky = Sky.horizontal(
            hourAngleDegrees: hourAngle, declinationDegrees: p.declinationDegrees, latitude: coordinate.lat
        )
        return SunPosition(azimuth: sky.azimuth, altitude: sky.altitude)
    }
}

/// Shared spherical astronomy for the sun and the moon.
enum Sky {
    static func rad(_ d: Double) -> Double { d * .pi / 180 }
    static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// An angle wrapped into 0..<360.
    static func normalised(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// Julian day for an instant (UT; the few seconds of TT minus UT do not matter here).
    static func julianDay(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86_400 + 2_440_587.5
    }

    /// Azimuth (from north, clockwise) and altitude for a body at an hour angle and
    /// declination, seen from a latitude.
    static func horizontal(
        hourAngleDegrees: Double, declinationDegrees: Double, latitude: Double
    ) -> (azimuth: Double, altitude: Double) {
        let h = rad(hourAngleDegrees)
        let delta = rad(declinationDegrees)
        let phi = rad(latitude)
        let sinAlt = sin(phi) * sin(delta) + cos(phi) * cos(delta) * cos(h)
        let altitude = deg(asin(min(1, max(-1, sinAlt))))
        // Measured from south, westward; turned to from north, clockwise.
        let fromSouth = atan2(sin(h), cos(h) * sin(phi) - tan(delta) * cos(phi))
        return (normalised(deg(fromSouth) + 180), altitude)
    }
}

/// The sun's declination and the equation of time at an instant, from the NOAA solar
/// calculator equations.
struct SolarPosition {
    let declinationDegrees: Double
    let equationOfTimeMinutes: Double
    /// The sun's apparent ecliptic longitude, for the moon's phase.
    let apparentLongitudeDegrees: Double

    init(at date: Date) {
        let jd = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let t = (jd - 2_451_545) / 36_525
        func rad(_ d: Double) -> Double { d * .pi / 180 }
        func deg(_ r: Double) -> Double { r * 180 / .pi }

        let l0 = (280.46646 + t * (36_000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + t * (35_999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let c = sin(rad(m)) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(rad(2 * m)) * (0.019993 - 0.000101 * t)
            + sin(rad(3 * m)) * 0.000289
        let trueLong = l0 + c
        let omega = 125.04 - 1934.136 * t
        let appLong = trueLong - 0.00569 - 0.00478 * sin(rad(omega))
        let meanObliq = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliq = meanObliq + 0.00256 * cos(rad(omega))
        declinationDegrees = deg(asin(sin(rad(obliq)) * sin(rad(appLong))))
        apparentLongitudeDegrees = Sky.normalised(appLong)

        let y = pow(tan(rad(obliq / 2)), 2)
        let eqTime = y * sin(2 * rad(l0))
            - 2 * e * sin(rad(m))
            + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0))
            - 0.5 * y * y * sin(4 * rad(l0))
            - 1.25 * e * e * sin(2 * rad(m))
        equationOfTimeMinutes = 4 * deg(eqTime)
    }
}

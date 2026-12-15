import Foundation

// MARK: - Moon

/// Where the moon is in the sky from a place on the ground, in degrees.
public struct MoonPosition: Hashable, Sendable {
    /// Compass direction from true north, clockwise, 0 to 360.
    public let azimuth: Double
    /// Height of the moon's centre above the horizon as seen from the ground (parallax
    /// included, refraction not). Negative below the horizon.
    public let altitude: Double
    /// Distance from the centre of the Earth, in kilometres.
    public let distanceKm: Double

    public init(azimuth: Double, altitude: Double, distanceKm: Double) {
        self.azimuth = azimuth
        self.altitude = altitude
        self.distanceKm = distanceKm
    }

    /// True while the moon's upper edge is above the horizon (refraction included).
    public var isUp: Bool { altitude > -0.83 }
}

/// How much of the moon is lit, and where it is in its monthly cycle.
public struct MoonPhase: Hashable, Sendable {
    /// The eight named phases, in cycle order from new moon.
    public enum Name: String, CaseIterable, Sendable {
        case newMoon, waxingCrescent, firstQuarter, waxingGibbous
        case fullMoon, waningGibbous, lastQuarter, waningCrescent

        /// "New moon", "Waxing crescent", "First quarter" and so on.
        public var displayName: String {
            switch self {
            case .newMoon: "New moon"
            case .waxingCrescent: "Waxing crescent"
            case .firstQuarter: "First quarter"
            case .waxingGibbous: "Waxing gibbous"
            case .fullMoon: "Full moon"
            case .waningGibbous: "Waning gibbous"
            case .lastQuarter: "Last quarter"
            case .waningCrescent: "Waning crescent"
            }
        }
    }

    /// Lit fraction of the disc, 0 (new) to 1 (full).
    public let illumination: Double
    /// Where the moon is in its cycle: 0 new, 0.25 first quarter, 0.5 full, 0.75 last
    /// quarter, back to 1. The moon's ecliptic longitude minus the sun's, over 360 degrees.
    public let cycle: Double

    public init(illumination: Double, cycle: Double) {
        self.illumination = illumination
        self.cycle = cycle
    }

    /// True from new moon to full moon, while the lit part grows.
    public var isWaxing: Bool { cycle < 0.5 }

    /// The named phase. New, first quarter, full and last quarter each cover an eighth of
    /// the cycle centred on the exact moment, about 3.7 days.
    public var name: Name {
        Name.allCases[Int((cycle * 8 + 0.5).rounded(.down)) % 8]
    }
}

public enum Moon {
    /// The moon's phase at an instant. The same everywhere on Earth.
    public static func phase(on date: Date) -> MoonPhase {
        let moon = Ecliptic(at: date)
        let sunLongitude = SolarPosition(at: date).apparentLongitudeDegrees
        let difference = Sky.normalised(moon.longitude - sunLongitude)
        // Elongation from the sun; with the sun so far away the phase angle is 180 minus it.
        let cosElongation = cos(Sky.rad(moon.latitude)) * cos(Sky.rad(difference))
        let illumination = (1 - cosElongation) / 2
        return MoonPhase(illumination: illumination, cycle: difference / 360)
    }

    /// The moon's azimuth and altitude at an instant, seen from a coordinate.
    ///
    /// Uses the low-precision lunar formulae of the Astronomical Almanac (section D, good to
    /// about 0.3 degrees in longitude and 0.2 in latitude), then corrects for parallax, which
    /// lowers the moon by up to a degree near the horizon. Good to well under a degree.
    public static func position(at coordinate: Coordinate, on date: Date) -> MoonPosition {
        let moon = Ecliptic(at: date)
        let jd = Sky.julianDay(date)
        let t = (jd - 2_451_545) / 36_525
        let obliquity = Sky.rad(23.439_291 - 0.013_004_2 * t)
        let lambda = Sky.rad(moon.longitude)
        let beta = Sky.rad(moon.latitude)
        let rightAscension = Sky.deg(atan2(
            sin(lambda) * cos(obliquity) - tan(beta) * sin(obliquity), cos(lambda)
        ))
        let declination = Sky.deg(asin(sin(beta) * cos(obliquity) + cos(beta) * sin(obliquity) * sin(lambda)))
        // Greenwich mean sidereal time (IAU 1982), in degrees.
        let gmst = 280.460_618_37 + 360.985_647_366_29 * (jd - 2_451_545) + t * t * 0.000_387_933
        let hourAngle = gmst + coordinate.lon - rightAscension
        let geocentric = Sky.horizontal(
            hourAngleDegrees: hourAngle, declinationDegrees: declination, latitude: coordinate.lat
        )
        // Parallax in altitude: sin p = sin(horizontal parallax) * cos(altitude).
        let parallax = Sky.deg(asin(sin(Sky.rad(moon.parallax)) * cos(Sky.rad(geocentric.altitude))))
        let distance = Geo.earthRadiusMeters / 1000 / sin(Sky.rad(moon.parallax))
        return MoonPosition(azimuth: geocentric.azimuth, altitude: geocentric.altitude - parallax, distanceKm: distance)
    }

    /// The moon's geocentric ecliptic longitude, latitude and horizontal parallax in degrees,
    /// from the Astronomical Almanac's low-precision formulae.
    struct Ecliptic {
        let longitude: Double
        let latitude: Double
        let parallax: Double

        init(at date: Date) {
            let t = (Sky.julianDay(date) - 2_451_545) / 36_525
            func s(_ a: Double, _ b: Double) -> Double { sin(Sky.rad(a + b * t)) }
            func c(_ a: Double, _ b: Double) -> Double { cos(Sky.rad(a + b * t)) }
            longitude = Sky.normalised(
                218.32 + 481_267.881 * t
                    + 6.29 * s(135.0, 477_198.87) - 1.27 * s(259.3, -413_335.36)
                    + 0.66 * s(235.7, 890_534.22) + 0.21 * s(269.9, 954_397.74)
                    - 0.19 * s(357.5, 35_999.05) - 0.11 * s(186.5, 966_404.03)
            )
            latitude = 5.13 * s(93.3, 483_202.02) + 0.28 * s(228.2, 960_400.89)
                - 0.28 * s(318.3, 6_003.15) - 0.17 * s(217.6, -407_332.21)
            parallax = 0.9508
                + 0.0518 * c(135.0, 477_198.87) + 0.0095 * c(259.3, -413_335.36)
                + 0.0078 * c(235.7, 890_534.22) + 0.0028 * c(269.9, 954_397.74)
        }
    }
}

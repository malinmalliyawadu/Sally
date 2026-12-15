import Foundation
import SallyCore
import SwiftUI

/// The light over a place at a moment: which inks, and where the sun is.
nonisolated struct LandLight: Hashable, Sendable {
    enum Mood: String, CaseIterable, Sendable { case dawn, day, golden, dusk, night }

    let mood: Mood
    /// Degrees from north, clockwise.
    let sunAzimuth: Double
    /// Degrees above the horizon.
    let sunAltitude: Double
    /// The moon, when known (from `init(at:date:)`); drawn at night when it is in frame.
    let moon: Moon?

    nonisolated struct Moon: Hashable, Sendable {
        let azimuth: Double
        let altitude: Double
        /// Lit fraction, 0 new to 1 full.
        let illumination: Double
        let isWaxing: Bool
    }

    init(at coordinate: Coordinate, date: Date) {
        let sun = Sun.position(at: coordinate, on: date)
        let moonPosition = SallyCore.Moon.position(at: coordinate, on: date)
        let phase = SallyCore.Moon.phase(on: date)
        self.init(
            mood: Self.mood(altitude: sun.altitude, azimuth: sun.azimuth),
            sunAzimuth: sun.azimuth,
            sunAltitude: sun.altitude,
            moon: Moon(
                azimuth: moonPosition.azimuth, altitude: moonPosition.altitude,
                illumination: phase.illumination, isWaxing: phase.isWaxing
            )
        )
    }

    init(mood: Mood, sunAzimuth: Double, sunAltitude: Double) {
        self.init(mood: mood, sunAzimuth: sunAzimuth, sunAltitude: sunAltitude, moon: nil)
    }

    init(mood: Mood, sunAzimuth: Double, sunAltitude: Double, moon: Moon?) {
        self.mood = mood
        self.sunAzimuth = sunAzimuth
        self.sunAltitude = sunAltitude
        self.moon = moon
    }

    /// A typical light for a mood, with the sun where it usually is in New Zealand at that
    /// time (north at midday, east at dawn, west at dusk). For previews and the lab.
    static func typical(_ mood: Mood) -> LandLight {
        switch mood {
        case .dawn: LandLight(mood: .dawn, sunAzimuth: 75, sunAltitude: -1)
        case .day: LandLight(mood: .day, sunAzimuth: 20, sunAltitude: 52)
        case .golden: LandLight(mood: .golden, sunAzimuth: 292, sunAltitude: 6)
        case .dusk: LandLight(mood: .dusk, sunAzimuth: 298, sunAltitude: -1.5)
        case .night: LandLight(mood: .night, sunAzimuth: 200, sunAltitude: -30,
                               moon: Moon(azimuth: 80, altitude: 8, illumination: 0.8, isWaxing: true))
        }
    }

    /// The mood for a sun position: night below -6 degrees, dawn or dusk to 3 degrees,
    /// golden to 12, then day.
    static func mood(altitude: Double, azimuth: Double) -> Mood {
        let morning = azimuth < 180
        if altitude < -6 { return .night }
        if altitude < 3 { return morning ? .dawn : .dusk }
        if altitude < 12 { return .golden }
        return .day
    }

    /// The mood before this one, for "the light comes up".
    var earlierMood: Mood {
        switch mood {
        case .night: .night
        case .dawn: .night
        case .golden: sunAzimuth < 180 ? .dawn : .day
        case .day: .dawn
        case .dusk: .golden
        }
    }

    var inks: LandInks { LandInks.poster(mood) }

    /// The inks for a particular poster: its palette comes from the subject's seed, its land
    /// from the region.
    func inks(seed: Int, region: LandRegion) -> LandInks { LandInks.poster(mood, palette: seed, region: region) }

    /// A title over the sky, at least 4.5:1 against both sky bands it can sit on (the top of
    /// the poster down to `titleZoneBottom(horizon:)`).
    var titleInk: Color { inks.title.color }
    /// The line under the title, also at least 4.5:1 there.
    var secondaryInk: Color { inks.secondary.color }
    /// A flat colour that matches the bottom of the art, for panels that grow out of it. The
    /// art itself reports the colour it actually ends in (`LandArt.foregroundInk`).
    var foregroundInk: Color { inks.foreground.color }
    /// The sky is dark at the top: use light status bar content.
    var isDark: Bool { inks.isDark }

    /// The lowest point, as a fraction of the poster height from the top, that title and
    /// secondary text may reach and keep their contrast, for a poster drawn with `horizon`.
    static func titleZoneBottom(horizon: CGFloat) -> CGFloat {
        horizon * CGFloat(LandInks.skyBandEdges.y) - CGFloat(LandInks.skyWobble) * 1.1
    }

    /// Direction to the light that shades the land, in grid axes (x east, y south, z up).
    /// Below the horizon the land keeps a low, raking light from the same side.
    var shadingDirection: SIMD3<Double> {
        let az: Double, alt: Double
        switch mood {
        case .night:
            if let moon, moon.altitude > 0 { az = moon.azimuth; alt = max(moon.altitude, 18) }
            else { az = sunAzimuth + 180; alt = 30 }
        case .dawn, .dusk: az = sunAzimuth; alt = max(sunAltitude, 9)
        case .golden: az = sunAzimuth; alt = max(sunAltitude, 9)
        case .day: az = sunAzimuth; alt = min(max(sunAltitude, 20), 30)
        }
        return Self.vector(azimuth: az, altitude: alt)
    }

    /// The disc in the sky: the sun by day, the moon at night. Nil when neither is up.
    var disc: (azimuth: Double, altitude: Double, kind: DiscKind)? {
        switch mood {
        case .night:
            guard let moon, moon.altitude > -0.5 else {
                if moon == nil { return (sunAzimuth + 180, 22, .moon(illumination: 1, waxing: true)) }
                return nil
            }
            guard moon.illumination > 0.04 else { return nil }
            return (moon.azimuth, moon.altitude, .moon(illumination: moon.illumination, waxing: moon.isWaxing))
        case .dawn, .dusk:
            // The sun sits on the horizon line, a little above, so the disc reads.
            return (sunAzimuth, max(sunAltitude, 0) + 3.5, .sun)
        case .golden, .day:
            return (sunAzimuth, sunAltitude, .sun)
        }
    }

    enum DiscKind: Hashable, Sendable {
        case sun
        case moon(illumination: Double, waxing: Bool)
    }

    static func vector(azimuth: Double, altitude: Double) -> SIMD3<Double> {
        let a = azimuth * .pi / 180, e = altitude * .pi / 180
        return SIMD3(sin(a) * cos(e), -cos(a) * cos(e), sin(e))
    }
}

/// One flat ink, sRGB.
nonisolated struct Ink: Hashable, Sendable {
    let r: Float, g: Float, b: Float

    init(_ hex: UInt32) {
        r = Float((hex >> 16) & 255) / 255
        g = Float((hex >> 8) & 255) / 255
        b = Float(hex & 255) / 255
    }

    init(r: Float, g: Float, b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// This ink moved `t` of the way toward `other`, still one flat ink.
    func mixed(with other: Ink, _ t: Float) -> Ink {
        Ink(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    var simd: SIMD4<Float> { SIMD4(r, g, b, 1) }
    var color: Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: 1) }
    var cgColor: CGColor { CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }

    /// WCAG relative luminance.
    var luminance: Double {
        func lin(_ c: Float) -> Double {
            let c = Double(c)
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    func contrast(with other: Ink) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Where in the country a poster is: the land takes its colours from it (tawny tussock country
/// east of the Alps, blue-green rain forest in the west and south-west, fresh green up north).
nonisolated enum LandRegion: String, Sendable, CaseIterable {
    case north, temperate, tawny, west

    static func of(_ c: Coordinate) -> LandRegion {
        if c.lat > -39.3 { return .north }
        if c.lat < -40.4 {
            // South Island: the divide runs roughly from Farewell Spit to Fiordland's east edge.
            let divideLon = 172.6 + (c.lat + 40.6) * (4.0 / 4.1)   // 172.6 at -40.6, about 168.6 at -44.7
            if c.lon < divideLon - 0.25 || (c.lat < -44.6 && c.lon < 167.95) { return .west }
            if c.lat < -42.3, c.lat > -46.0, c.lon < 173.2, c.lon > divideLon + 0.1 { return .tawny }
        }
        return .temperate
    }
}

/// The inks for one poster: a sky palette (several per mood, picked by the subject's seed, so
/// neighbours in a pager differ), land inks for the mood and region, and the near layer.
/// Flat, printed-looking: like a screen print, each pixel is exactly one of these.
nonisolated struct LandInks: Sendable {
    // Sky, top to horizon.
    let sky: [Ink]
    let disc: Ink
    let star: Ink
    let cloud: Ink
    let water: Ink
    let waterLit: Ink
    let snowLit: Ink
    let snowShade: Ink
    let mist: Ink
    /// Lowland, bush, tussock, rock.
    let lit: [Ink]
    let shade: [Ink]
    /// The near layer: plants (deep ink and one lit tone), the near hill and its road.
    let plant: Ink
    let plantLit: Ink
    let hill: Ink
    let hillLit: Ink
    let road: Ink
    let title: Ink
    let secondary: Ink
    let foreground: Ink
    let isDark: Bool
    /// Aerial perspective: how far each distance step moves toward the mist ink.
    let mistSteps: SIMD4<Float>

    /// Where the three sky band edges sit, as fractions of the horizon line's height.
    static let skyBandEdges = SIMD3<Float>(0.40, 0.70, 0.88)
    /// How far the band edges wave, as a fraction of the poster height.
    static let skyWobble: Float = 0.022

    static let deepInk: UInt32 = 0x143B4E
    static let paper: UInt32 = 0xFFF6E2

    /// A sky: four bands top to horizon, the disc, the water and the distance mist under it.
    struct Sky: Sendable {
        let bands: [UInt32]
        let disc: UInt32
        let cloud: UInt32
        let water: UInt32
        let waterLit: UInt32
        let mist: UInt32
    }

    /// Every title ink keeps 4.5:1 over the top two bands of every sky here (checked by the
    /// land agent's contrast script; keep it so when adding one).
    static func skies(_ mood: LandLight.Mood) -> [Sky] {
        switch mood {
        case .dawn: [
            Sky(bands: [0x4E5596, 0x76619F, 0xE89A94, 0xFBCFA6], disc: 0xFFF1D6, cloud: 0x5F5A93, water: 0x3C4C86, waterLit: 0xF6B7A0, mist: 0xC99AB4),
            Sky(bands: [0x2E4470, 0x5B5A8E, 0xD98FA0, 0xF8C8B8], disc: 0xFFEFE0, cloud: 0x46507E, water: 0x2F4270, waterLit: 0xF3B9B4, mist: 0xB896B4),
            Sky(bands: [0x1E4A5E, 0x3E6E7E, 0xE7B07A, 0xF9E0A6], disc: 0xFFF4D2, cloud: 0x2F5D6E, water: 0x23506A, waterLit: 0xF4D49A, mist: 0xA9A99A),
        ]
        case .day: [
            Sky(bands: [0x4FB0D6, 0x86CBE0, 0xBFE3E3, 0xE6F0DC], disc: 0xFFF8E4, cloud: 0xFFFDF4, water: 0x0B6E8E, waterLit: 0x8FDAD8, mist: 0xA9D8DC),
            Sky(bands: [0x7FD0CC, 0xA8DDD3, 0xD2EBDA, 0xF4F0DC], disc: 0xFFFCEE, cloud: 0xFFFBEE, water: 0x13778A, waterLit: 0xA6E6DA, mist: 0xB7DCD2),
            Sky(bands: [0xF2E3C2, 0xF6EBD0, 0xF9F1DE, 0xFCF7EA], disc: 0xFFFFFF, cloud: 0xFFFFFF, water: 0x1F6E9A, waterLit: 0xBFE2EE, mist: 0x9DB9D2),
            Sky(bands: [0x58A9DB, 0x7CC0E6, 0xA6D6EE, 0xD2EAF2], disc: 0xFFF6DA, cloud: 0xFFFFFF, water: 0x0A5F8E, waterLit: 0x9BD7EE, mist: 0x9CCBE4),
        ]
        case .golden: [
            Sky(bands: [0xE9A94F, 0xF2C26A, 0xF7D488, 0xFBE6B4], disc: 0xFFF5DC, cloud: 0xFFEFCB, water: 0x1C5670, waterLit: 0xF7C873, mist: 0xEBB678),
            Sky(bands: [0xF0907A, 0xF6B08F, 0xFBD3B0, 0xFFEBD2], disc: 0xFFF8E8, cloud: 0xFFF1DE, water: 0x2B4E6E, waterLit: 0xFFC9A6, mist: 0xEDA996),
            Sky(bands: [0x6FB7B0, 0xA9CFB0, 0xE8C45A, 0xF3DB8C], disc: 0xFFF3CC, cloud: 0xF7EBC4, water: 0x1A5A66, waterLit: 0xF3D27A, mist: 0xC9C08A),
            Sky(bands: [0xD99A9E, 0xEDB3A6, 0xF7C9A0, 0xFCE0C0], disc: 0xFFF4E2, cloud: 0xFFEADB, water: 0x3A4A6E, waterLit: 0xF9C9A4, mist: 0xDDA9A4),
        ]
        case .dusk: [
            Sky(bands: [0x2B2A5E, 0x6A3F7C, 0xE0605E, 0xFFAE6B], disc: 0xFFE2A8, cloud: 0x4A3470, water: 0x33356E, waterLit: 0xFF9D6B, mist: 0xB0587A),
            Sky(bands: [0x3A1F45, 0x74345F, 0xC9607A, 0xF2A08F], disc: 0xFFE6C4, cloud: 0x5A2A55, water: 0x3B2850, waterLit: 0xF59C8C, mist: 0xA35677),
            Sky(bands: [0x182850, 0x33406E, 0xD9826A, 0xFFC08A], disc: 0xFFEBC0, cloud: 0x283660, water: 0x22315E, waterLit: 0xFFB27E, mist: 0x8A6A86),
        ]
        case .night: [
            Sky(bands: [0x0A1430, 0x10204A, 0x1A3263, 0x28487C], disc: 0xF4F0DA, cloud: 0x1A2A52, water: 0x0E1D42, waterLit: 0x8FA5CF, mist: 0x2A4677),
            Sky(bands: [0x120F2E, 0x231C4E, 0x35306E, 0x4B4A8A], disc: 0xF6F0E0, cloud: 0x2A2558, water: 0x16163E, waterLit: 0x9C9AD0, mist: 0x3A3A74),
            Sky(bands: [0x08202A, 0x0F3340, 0x1A4A57, 0x2B6470], disc: 0xF0F2DE, cloud: 0x163A48, water: 0x0A2630, waterLit: 0x8CC0C4, mist: 0x2A5862),
        ]
        }
    }

    /// The land for a mood and region: lit and shaded lowland, bush, tussock and rock.
    static func land(_ mood: LandLight.Mood, region: LandRegion) -> (lit: [UInt32], shade: [UInt32]) {
        switch (mood, region) {
        case (.day, .north): ([0x9DBE5A, 0x5CA05A, 0xD9B65C, 0xC98F5E], [0x5C8C4A, 0x1F6A4A, 0xA8813F, 0x7D6A78])
        case (.day, .temperate): ([0x8DB05A, 0x5C9A5B, 0xD9B65C, 0xC98F5E], [0x4F8050, 0x1F6250, 0xA8813F, 0x7D6A78])
        case (.day, .tawny): ([0xD9B65C, 0x7E9A58, 0xE0A85A, 0xC98F5E], [0xA8813F, 0x3F6A4C, 0xA9733F, 0x7D6A78])
        case (.day, .west): ([0x6FA370, 0x3F8A6E, 0xB9B47A, 0x9AA0A8], [0x3F7660, 0x155447, 0x7E8257, 0x5E6A80])
        case (.golden, .tawny): ([0xEAB04A, 0x9C9A44, 0xE09040, 0xC9774A], [0x9A6A3A, 0x3E5A3A, 0x7A4F3F, 0x5A4258])
        case (.golden, .west): ([0xB6A24A, 0x4F7F4A, 0xD98B3A, 0xB8808A], [0x3F5E44, 0x173F3E, 0x6E5040, 0x4E4662])
        case (.golden, _): ([0xE2A63B, 0x6F8F3A, 0xD98B3A, 0xC9774A], [0x4C6B3C, 0x1E4A42, 0x7A4F3F, 0x5A4258])
        case (.dawn, _): ([0x9DAA6E, 0x4F7A64, 0xD7A27F, 0xB98C99], [0x4D5F74, 0x2C4561, 0x6E5A7E, 0x5A5283])
        case (.dusk, _): ([0xC7694F, 0x5B5070, 0xD97757, 0xB65E6A], [0x3B3560, 0x1F2350, 0x4D3563, 0x3A2E62])
        case (.night, _): ([0x2F5573, 0x1D4058, 0x3A5678, 0x48608A], [0x132A48, 0x0C1D36, 0x182C50, 0x1D2F58])
        }
    }

    static func poster(_ mood: LandLight.Mood) -> LandInks { poster(mood, palette: 0, region: .temperate) }

    /// `palette` picks one of `skies(mood)` (wrapping).
    static func poster(_ mood: LandLight.Mood, palette: Int, region: LandRegion) -> LandInks {
        let skies = skies(mood)
        let sky = skies[((palette % skies.count) + skies.count) % skies.count]
        let land = land(mood, region: region)
        let lit = land.lit.map(Ink.init), shade = land.shade.map(Ink.init)
        func make(snow: (UInt32, UInt32), star: UInt32, plant: (UInt32, UInt32), hill: (UInt32, UInt32), road: UInt32,
                  title: UInt32, secondary: UInt32, isDark: Bool, steps: SIMD4<Float>) -> LandInks {
            LandInks(sky: sky.bands.map(Ink.init), disc: Ink(sky.disc), star: Ink(star), cloud: Ink(sky.cloud),
                     water: Ink(sky.water), waterLit: Ink(sky.waterLit), snowLit: Ink(snow.0), snowShade: Ink(snow.1),
                     mist: Ink(sky.mist), lit: lit, shade: shade,
                     plant: Ink(plant.0), plantLit: Ink(plant.1), hill: Ink(hill.0), hillLit: Ink(hill.1), road: Ink(road),
                     title: Ink(title), secondary: Ink(secondary), foreground: shade[1], isDark: isDark, mistSteps: steps)
        }
        switch mood {
        case .dawn:
            return make(snow: (0xFFE4DA, 0x8E8DC0), star: 0xFFF1D6, plant: (0x221A38, 0x5C5680), hill: (0x34405F, 0x8C7192),
                        road: 0xF4CDB8, title: paper, secondary: 0xFFE9D2, isDark: true, steps: SIMD4(0.12, 0.26, 0.42, 0.6))
        case .day:
            return make(snow: (0xFFFFFF, 0x9DC0DA), star: 0xFFFFFF, plant: (0x0E2A20, 0x2F6E55), hill: (0x2C6A4E, 0x6E9F55),
                        road: 0xF6EBCF, title: deepInk, secondary: deepInk, isDark: false, steps: SIMD4(0.08, 0.2, 0.36, 0.55))
        case .golden:
            // Alpenglow: cream snow vanished into the cream of the sky low down.
            return make(snow: (0xEE8A7E, 0x8F6F96), star: 0xFFF5DC, plant: (0x2A2117, 0xA8743A), hill: (0x3A5634, 0xC9913E),
                        road: 0xFCE6B8, title: deepInk, secondary: deepInk, isDark: false, steps: SIMD4(0.1, 0.24, 0.42, 0.62))
        case .dusk:
            return make(snow: (0xFFC9B0, 0x7A6AA6), star: 0xFFE2A8, plant: (0x16142F, 0x553765), hill: (0x2B2450, 0x7A4468),
                        road: 0xE9A98C, title: paper, secondary: 0xFFE2CC, isDark: true, steps: SIMD4(0.12, 0.26, 0.42, 0.6))
        case .night:
            return make(snow: (0xB9C9E8, 0x4A5F94), star: 0xE9ECF6, plant: (0x050D1A, 0x1B3254), hill: (0x0D1E34, 0x213E62),
                        road: 0x5D76A4, title: paper, secondary: 0xDCE3F2, isDark: true, steps: SIMD4(0.12, 0.25, 0.4, 0.56))
        }
    }
}

/// The relief map's inks for one light.
nonisolated struct LandMapInks: Sendable {
    let water: Ink
    let waterEdge: Ink
    let snowLit: Ink
    let snowShade: Ink
    let lit: [Ink]
    let shade: [Ink]
    /// The pale edge on the lit side of each paper layer, and how much of it.
    let paperEdge: Ink
    let paperEdgeAmount: Float
    /// How much the paper layer's shadow darkens (multiplier).
    let contourShadow: Float
    let highway: Ink
    let highwayCasing: Ink
    let road: Ink
    let river: Ink
    let trail: Ink
    let trailRing: Ink

    static func map(_ mood: LandLight.Mood) -> LandMapInks {
        switch mood {
        case .day:
            LandMapInks(
                water: Ink(0x136F93), waterEdge: Ink(0x5FAFC4), snowLit: Ink(0xFFFFFF), snowShade: Ink(0xA9C9DC),
                lit: [Ink(0x8CC06A), Ink(0x5FA75B), Ink(0xE0BE62), Ink(0xD08E58)],
                shade: [Ink(0x5E9E58), Ink(0x3B8150), Ink(0xBF9348), Ink(0xA96A4A)],
                paperEdge: Ink(0xFFFFFF), paperEdgeAmount: 0.28, contourShadow: 0.80,
                highway: Ink(LandInks.paper), highwayCasing: Ink(0x6E5A3C), road: Ink(0xFFF1D2),
                river: Ink(0x136F93), trail: Ink(0xC93D1B), trailRing: Ink(LandInks.paper)
            )
        case .golden:
            LandMapInks(
                water: Ink(0x17506B), waterEdge: Ink(0x4D8C99), snowLit: Ink(0xFFF0DA), snowShade: Ink(0xC9B7C0),
                lit: [Ink(0x7FA650), Ink(0xB9B44C), Ink(0xEBA948), Ink(0xDB7A45)],
                shade: [Ink(0x4D7F4C), Ink(0x7F8D45), Ink(0xC07C3E), Ink(0xA9523F)],
                paperEdge: Ink(0xFFF6E2), paperEdgeAmount: 0.28, contourShadow: 0.80,
                highway: Ink(LandInks.paper), highwayCasing: Ink(0x5A3F2A), road: Ink(0xFFEBC8),
                river: Ink(0x17506B), trail: Ink(0xC93D1B), trailRing: Ink(LandInks.paper)
            )
        case .dawn:
            LandMapInks(
                water: Ink(0x34497F), waterEdge: Ink(0x7486B6), snowLit: Ink(0xFFEDE6), snowShade: Ink(0xB7B0D6),
                lit: [Ink(0x9CB37A), Ink(0x7C9E7A), Ink(0xE2B08F), Ink(0xD08F96)],
                shade: [Ink(0x768F6E), Ink(0x5C7C6C), Ink(0xB98C7E), Ink(0xA2707F)],
                paperEdge: Ink(0xFFF1EA), paperEdgeAmount: 0.26, contourShadow: 0.82,
                highway: Ink(LandInks.paper), highwayCasing: Ink(0x4E4466), road: Ink(0xFFEBDD),
                river: Ink(0x34497F), trail: Ink(0xC93D1B), trailRing: Ink(LandInks.paper)
            )
        case .dusk:
            LandMapInks(
                water: Ink(0x2A2B5C), waterEdge: Ink(0x5A4E83), snowLit: Ink(0xFFD3BE), snowShade: Ink(0x9C86B4),
                lit: [Ink(0x7F5D7C), Ink(0x9A6680), Ink(0xD07E6E), Ink(0xE59A76)],
                shade: [Ink(0x5E4A6E), Ink(0x734F72), Ink(0xA85E66), Ink(0xBF7366)],
                paperEdge: Ink(0xFFE0CC), paperEdgeAmount: 0.24, contourShadow: 0.82,
                highway: Ink(0xFFE0CC), highwayCasing: Ink(0x2A2450), road: Ink(0xF3C9B5),
                river: Ink(0x2A2B5C), trail: Ink(0xFFE0CC), trailRing: Ink(0x2A2450)
            )
        case .night:
            LandMapInks(
                water: Ink(0x0B1735), waterEdge: Ink(0x1B2D5A), snowLit: Ink(0xA9BCE3), snowShade: Ink(0x7189BD),
                lit: [Ink(0x1F3D63), Ink(0x28497A), Ink(0x34588C), Ink(0x476CA3)],
                shade: [Ink(0x193356), Ink(0x203D69), Ink(0x2A4A7A), Ink(0x3A5B8F)],
                paperEdge: Ink(0xA9BCE3), paperEdgeAmount: 0.20, contourShadow: 0.82,
                highway: Ink(0x8FA5CF), highwayCasing: Ink(0x0B1735), road: Ink(0x6F86B4),
                river: Ink(0x0B1735), trail: Ink(0xFFF6E2), trailRing: Ink(0x0B1735)
            )
        }
    }
}

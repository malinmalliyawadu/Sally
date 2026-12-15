import Foundation

// MARK: - Geometry

public enum Geo {
    /// Mean Earth radius in metres, as used by every distance in SallyCore.
    public static let earthRadiusMeters = 6_371_000.0

    /// Great-circle distance in metres.
    public static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        distance(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
    }

    /// Great-circle (haversine) distance in metres between two points in degrees.
    @inline(__always)
    static func distance(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let la1 = lat1 * .pi / 180
        let la2 = lat2 * .pi / 180
        let sLat = sin(dLat / 2)
        let sLon = sin(dLon / 2)
        let h = sLat * sLat + cos(la1) * cos(la2) * sLon * sLon
        return 2 * earthRadiusMeters * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from a to b in degrees, 0 = north, clockwise.
    public static func bearing(from a: Coordinate, to b: Coordinate) -> Double {
        let la1 = a.lat * .pi / 180
        let la2 = b.lat * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let y = sin(dLon) * cos(la2)
        let x = cos(la1) * sin(la2) - sin(la1) * cos(la2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    /// "N", "NE", "E" and so on. Accepts any bearing, including negative ones and ones past 360.
    public static func compassPoint(_ bearing: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        guard bearing.isFinite else { return "N" }
        let normalised = bearing.truncatingRemainder(dividingBy: 360)
        let positive = normalised < 0 ? normalised + 360 : normalised
        return points[Int((positive + 22.5) / 45) % 8]
    }

    /// Full compass word for accessibility: "north", "north-east" and so on.
    public static func compassWord(_ bearing: Double) -> String {
        switch compassPoint(bearing) {
        case "NE": "north-east"
        case "E": "east"
        case "SE": "south-east"
        case "S": "south"
        case "SW": "south-west"
        case "W": "west"
        case "NW": "north-west"
        default: "north"
        }
    }

    /// Rough drive time in minutes for when there is no signal to ask Maps. Straight-line
    /// distance times a winding factor at open-road and town speeds.
    public static func roughDriveMinutes(distanceMeters: Double) -> Int {
        let roadKm = max(0, distanceMeters) / 1000 * 1.35
        let speed = roadKm < 5 ? 35.0 : (roadKm < 20 ? 55.0 : 75.0)
        return max(1, Int((roadKm / speed * 60).rounded()))
    }
}

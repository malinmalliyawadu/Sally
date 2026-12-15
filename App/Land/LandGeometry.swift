import Foundation
import SallyCore
import simd

/// The land grid: Web Mercator at zoom 9 pixels (256 per tile) over New Zealand. Origin tile
/// x 492, y 307; 5120 by 6912 samples; x grows east and y grows south. See the resource format
/// in `LandData`.
nonisolated enum LandGrid {
    static let width = 5120
    static let height = 6912
    static let tileSize = 256
    static let originTileX = 492.0
    static let originTileY = 307.0
    /// Metres on the ground per grid unit at the equator; multiply by cos(latitude).
    static let metresPerUnitAtEquator = 305.748

    /// Grid position of a coordinate (fractional; may fall outside the grid).
    static func point(_ c: Coordinate) -> SIMD2<Double> {
        let x = (c.lon + 180) / 360 * 512
        let latR = c.lat * .pi / 180
        let y = (1 - asinh(tan(latR)) / .pi) / 2 * 512
        return SIMD2((x - originTileX) * 256, (y - originTileY) * 256)
    }

    /// The coordinate at a grid position.
    static func coordinate(_ p: SIMD2<Double>) -> Coordinate {
        let x = p.x / 256 + originTileX
        let y = p.y / 256 + originTileY
        let lon = x / 512 * 360 - 180
        let lat = atan(sinh(.pi * (1 - 2 * y / 512))) * 180 / .pi
        return Coordinate(lat: lat, lon: lon)
    }

    /// Metres on the ground for one grid unit at a latitude.
    static func metresPerUnit(lat: Double) -> Double {
        metresPerUnitAtEquator * cos(lat * .pi / 180)
    }

    /// Metres per grid unit at a grid row.
    static func metresPerUnit(gridY: Double) -> Double {
        metresPerUnit(lat: coordinate(SIMD2(0, gridY)).lat)
    }

    /// Horizontal unit vector, in grid axes (x east, y south), for a compass bearing.
    static func direction(bearing: Double) -> SIMD2<Double> {
        let b = bearing * .pi / 180
        return SIMD2(sin(b), -cos(b))
    }

    /// The compass bearing of a grid direction.
    static func bearing(of v: SIMD2<Double>) -> Double {
        let b = atan2(v.x, -v.y) * 180 / .pi
        return b < 0 ? b + 360 : b
    }

    /// New Zealand's mainland and near islands in grid units, for keeping the map on the land.
    static let newZealandBounds: (min: SIMD2<Double>, max: SIMD2<Double>) = {
        let a = point(Coordinate(lat: -34.2, lon: 166.3))
        let b = point(Coordinate(lat: -47.4, lon: 178.7))
        return (SIMD2(min(a.x, b.x), min(a.y, b.y)), SIMD2(max(a.x, b.x), max(a.y, b.y)))
    }()
}

/// A camera looking over the land in grid space. Heights (z) are in exaggerated grid units:
/// metres times `zScale`.
nonisolated struct LandCamera: Hashable, Sendable {
    var eye: SIMD3<Double>
    var forward: SIMD3<Double>
    var right: SIMD3<Double>
    var up: SIMD3<Double>
    /// Half the vertical field of view, as a tangent.
    var tanHalfFOV: Double
    var zScale: Double

    /// A level camera (no roll) at `eye`, turned to `bearing` and pitched `pitch` degrees above
    /// the horizontal (negative looks down).
    init(eye: SIMD3<Double>, bearing: Double, pitch: Double, verticalFOV: Double, zScale: Double) {
        let h = LandGrid.direction(bearing: bearing)
        let p = pitch * .pi / 180
        let f = SIMD3(h.x * cos(p), h.y * cos(p), sin(p))
        // y grows south, so the right-hand side of a view facing north is +x.
        let r = SIMD3(-h.y, h.x, 0)
        let u = simd_normalize(simd_cross(r, f))
        self.eye = eye
        forward = simd_normalize(f)
        right = simd_normalize(r)
        up = u.z < 0 ? -u : u
        tanHalfFOV = tan(verticalFOV * .pi / 360)
        self.zScale = zScale
    }

    /// Screen position, as fractions (0...1 from the top left) for a frame of `aspect`
    /// (width over height), of a point in camera space; nil behind the camera.
    func project(_ p: SIMD3<Double>, aspect: Double) -> SIMD2<Double>? {
        let v = p - eye
        let z = simd_dot(v, forward)
        guard z > 1e-6 else { return nil }
        let x = simd_dot(v, right) / (z * tanHalfFOV * aspect)
        let y = simd_dot(v, up) / (z * tanHalfFOV)
        return SIMD2((x + 1) / 2, (1 - y) / 2)
    }
}

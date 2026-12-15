import CoreGraphics
import Foundation
import SallyCore
import simd

/// The map's camera: a point on the ground it looks at, how wide the view is there, which way
/// is up, and how far it tilts from straight down.
nonisolated struct LandMapCamera: Hashable, Sendable {
    /// Grid units.
    var center: SIMD2<Double>
    var spanKilometres: Double
    /// Compass bearing at the top of the screen.
    var bearing: Double
    /// Degrees from straight down; 0 is a flat map.
    var pitch: Double

    static let verticalFOV = 30.0
    static let minimumSpan = 6.0
    static let maximumPitch = 60.0

    /// The widest span that still shows all of New Zealand in a view of `size`.
    static func maximumSpan(for size: CGSize) -> Double {
        let b = LandGrid.newZealandBounds
        let mpp = LandGrid.metresPerUnit(lat: -41)
        let w = (b.max.x - b.min.x) * mpp / 1000, h = (b.max.y - b.min.y) * mpp / 1000
        let aspect = size.height > 0 ? Double(size.width / size.height) : 0.5
        return max(w, h * aspect) * 1.08
    }

    /// The centre of New Zealand, for the whole-country view.
    static let newZealandCenter: SIMD2<Double> = {
        let b = LandGrid.newZealandBounds
        return (b.min + b.max) / 2
    }()

    var metresPerUnit: Double { LandGrid.metresPerUnit(gridY: center.y) }

    /// Relief is exaggerated more as the view widens, so the country still has shape.
    var exaggeration: Double {
        let t = min(max(log(spanKilometres / 6) / log(1200.0 / 6), 0), 1)
        return 1.5 * pow(4.2 / 1.5, t)
    }

    var zScale: Double { exaggeration / metresPerUnit }

    /// Everything a frame needs, for a view of `size` points.
    func frame(size: CGSize) -> LandMapFrame {
        let aspect = size.height > 0 ? Double(size.width / size.height) : 0.5
        let tanV = tan(Self.verticalFOV * .pi / 360)
        let tanH = tanV * aspect
        let spanUnits = spanKilometres * 1000 / metresPerUnit
        let distance = spanUnits / 2 / tanH
        let h = LandGrid.direction(bearing: bearing)
        let p = pitch * .pi / 180
        let forward = SIMD3(h.x * sin(p), h.y * sin(p), -cos(p))
        let up = SIMD3(h.x * cos(p), h.y * cos(p), sin(p))
        let target = SIMD3(center.x, center.y, 0)
        let eye = target - forward * distance
        // The grid is left-handed (y grows south), so "right" is given, not derived.
        let right = SIMD3(-h.y, h.x, 0)
        let view = Self.lookAt(eye: eye, forward: forward, right: right, up: up)
        let near = distance * 0.05
        let far = distance * 8
        let projection = Self.perspective(tanHalfV: tanV, aspect: aspect, near: near, far: far)
        return LandMapFrame(camera: self, size: size, eye: eye, viewProjection: projection * view,
                            zScale: zScale, tanHalfV: tanV, distance: distance)
    }

    static func lookAt(eye: SIMD3<Double>, forward f: SIMD3<Double>, right s: SIMD3<Double>, up u: SIMD3<Double>) -> simd_double4x4 {
        let f = simd_normalize(f), s = simd_normalize(s), u = simd_normalize(u)
        return simd_double4x4(rows: [
            SIMD4(s.x, s.y, s.z, -simd_dot(s, eye)),
            SIMD4(u.x, u.y, u.z, -simd_dot(u, eye)),
            SIMD4(-f.x, -f.y, -f.z, simd_dot(f, eye)),
            SIMD4(0, 0, 0, 1),
        ])
    }

    /// Right-handed perspective to Metal's clip space (z 0...1).
    static func perspective(tanHalfV: Double, aspect: Double, near: Double, far: Double) -> simd_double4x4 {
        let y = 1 / tanHalfV, x = y / aspect
        let z = far / (near - far)
        return simd_double4x4(rows: [
            SIMD4(x, 0, 0, 0),
            SIMD4(0, y, 0, 0),
            SIMD4(0, 0, z, z * near),
            SIMD4(0, 0, -1, 0),
        ])
    }
}

/// One frame of the map's camera, with the maths to go between the screen and the ground.
nonisolated struct LandMapFrame: Sendable {
    let camera: LandMapCamera
    let size: CGSize
    let eye: SIMD3<Double>
    let viewProjection: simd_double4x4
    let zScale: Double
    let tanHalfV: Double
    let distance: Double

    var inverseViewProjection: simd_double4x4 { viewProjection.inverse }

    /// Screen point (in points, origin top left) of a position in map space, and its clip w.
    func screen(_ p: SIMD3<Double>) -> (point: CGPoint, w: Double)? {
        let c = viewProjection * SIMD4(p, 1)
        guard c.w > 1e-6 else { return nil }
        let ndc = SIMD2(c.x, c.y) / c.w
        return (CGPoint(x: (ndc.x + 1) / 2 * size.width, y: (1 - ndc.y) / 2 * size.height), c.w)
    }

    /// The ray from the eye through a screen point.
    func ray(_ point: CGPoint) -> (origin: SIMD3<Double>, direction: SIMD3<Double>) {
        let nx = Double(point.x / max(size.width, 1)) * 2 - 1
        let ny = 1 - Double(point.y / max(size.height, 1)) * 2
        let inv = inverseViewProjection
        let a = inv * SIMD4(nx, ny, 0, 1), b = inv * SIMD4(nx, ny, 1, 1)
        let pa = SIMD3(a.x, a.y, a.z) / a.w, pb = SIMD3(b.x, b.y, b.z) / b.w
        return (pa, simd_normalize(pb - pa))
    }

    /// Where a screen point meets the horizontal plane at height `z` (map units).
    func ground(_ point: CGPoint, planeZ z: Double = 0) -> SIMD2<Double>? {
        let r = ray(point)
        guard r.direction.z < -1e-6 else { return nil }
        let t = (z - r.origin.z) / r.direction.z
        guard t > 0 else { return nil }
        let p = r.origin + r.direction * t
        return SIMD2(p.x, p.y)
    }

    /// Where a screen point meets the land, refined against the field's heights.
    func ground(_ point: CGPoint, field: LandField) -> (point: SIMD2<Double>, z: Double)? {
        var z = 0.0
        var p: SIMD2<Double>?
        for _ in 0..<4 {
            guard let q = ground(point, planeZ: z) else { return p.map { ($0, z) } }
            p = q
            z = max(field.height(q), 0) * zScale
        }
        return p.map { ($0, z) }
    }

    /// Screen position of a coordinate on the ground; nil off screen or behind a hill.
    func point(for coordinate: Coordinate, field: LandField) -> CGPoint? {
        let g = LandGrid.point(coordinate)
        let z = max(field.height(g), 0) * zScale
        let p = SIMD3(g.x, g.y, z)
        guard let s = screen(p) else { return nil }
        let margin: CGFloat = 24
        guard s.point.x > -margin, s.point.y > -margin, s.point.x < size.width + margin, s.point.y < size.height + margin
        else { return nil }
        // Hidden when the land rises above the line to the eye.
        if camera.pitch > 5 {
            let toEye = eye - p
            let steps = 24
            for i in 1..<steps {
                let f = Double(i) / Double(steps) * 0.5
                let q = p + toEye * f
                if max(field.height(SIMD2(q.x, q.y)), 0) * zScale > q.z + 0.02 { return nil }
            }
        }
        return s.point
    }
}

/// What the overlay of a `LandMap` uses to place things on the land. Changes with every frame
/// of the camera.
struct LandMapProjection: Sendable {
    let frame: LandMapFrame?
    let field: LandField

    static let empty = LandMapProjection(frame: nil, field: .empty)

    /// Screen position of a coordinate on the ground, nil when off screen or behind a hill.
    func point(for coordinate: Coordinate) -> CGPoint? {
        frame?.point(for: coordinate, field: field)
    }

    /// The coordinate on the land under a screen point.
    func coordinate(at point: CGPoint) -> Coordinate? {
        guard let g = frame?.ground(point, field: field) else { return nil }
        return LandGrid.coordinate(g.point)
    }

    /// Kilometres across the view at its centre.
    var spanKilometres: Double { frame?.camera.spanKilometres ?? 0 }
    var bearing: Double { frame?.camera.bearing ?? 0 }
}

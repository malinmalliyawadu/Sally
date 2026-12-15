import Observation
import QuartzCore
import SallyCore
import SwiftUI
import UIKit
import simd

/// The map: where it looks, in what light, with what drawn on it. Create one per map screen and
/// keep it (it holds the camera); hand it to `LandMap`.
@Observable
final class LandMapController {
    /// The camera as shown (rubber-banded while a gesture overshoots).
    private(set) var camera: LandMapCamera
    /// Updates in step with the camera, for the overlay.
    private(set) var projection: LandMapProjection = .empty
    /// Counts instant jumps, so the overlay can crossfade with the map.
    private(set) var jumps = 0

    var light: LandLight { didSet { if oldValue != light { requestDraw() } } }
    /// A drawn line across the land, for the trip: bold dots.
    var trail: [Coordinate] = [] { didSet { renderer?.setTrail(trail); requestDraw() } }
    var showsRoads = true { didSet { requestDraw() } }

    var center: Coordinate { LandGrid.coordinate(camera.center) }
    var spanKilometres: Double { camera.spanKilometres }
    var bearing: Double { camera.bearing }
    var pitch: Double { camera.pitch }

    // Plumbing to the view, ignored by observation.
    @ObservationIgnored var renderer: LandMapRenderer? {
        didSet { renderer?.setTrail(trail); updateProjection(); requestDraw() }
    }
    @ObservationIgnored var field: LandField = .empty {
        didSet {
            updateProjection()
            let loaded = field.width > 1
            if loaded != hasLand { hasLand = loaded }
        }
    }
    /// True once the land's heights are in, so what was worked out on a flat sea can be redone.
    private(set) var hasLand = false
    @ObservationIgnored var redraw: (() -> Void)?
    @ObservationIgnored var crossfade: (() -> Void)?
    @ObservationIgnored private(set) var viewSize: CGSize = .zero
    /// The camera the gestures drive, before rubber banding.
    @ObservationIgnored private var raw: LandMapCamera
    @ObservationIgnored private var motion: Motion?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private var pendingFlight: (() -> Void)?

    private enum Motion {
        case momentum(velocity: SIMD2<Double>)
        case flight(Flight)
        case settle(from: LandMapCamera, to: LandMapCamera, start: CFTimeInterval, duration: Double)
    }

    init(center: Coordinate? = nil, spanKilometres: Double = 1200, light: LandLight = .typical(.day)) {
        let c = center.map(LandGrid.point) ?? LandMapCamera.newZealandCenter
        let cam = LandMapCamera(center: c, spanKilometres: spanKilometres, bearing: 0, pitch: 0)
        camera = cam
        raw = cam
        self.light = light
    }

    // MARK: - Public moves

    /// Moves to a place. Animated moves take a natural arc (out, across, in), interruptible
    /// by touch; under Reduce Motion, or with `animated` false, the map jumps with a crossfade.
    /// `pitch`, when given, is the tilt to arrive at; otherwise the current tilt is kept.
    func fly(to coordinate: Coordinate, spanKilometres: Double? = nil, pitch: Double? = nil, animated: Bool = true) {
        var target = raw
        target.center = LandGrid.point(coordinate)
        if let spanKilometres { target.spanKilometres = spanKilometres }
        if let pitch { target.pitch = pitch }
        move(to: clamped(target), animated: animated)
    }

    /// Turns the map to `bearing` and tilts it to `pitch` (degrees) about the middle of the
    /// view, keeping what is there. Either may be left as it is.
    func setView(bearing: Double? = nil, pitch: Double? = nil, animated: Bool = true) {
        var target = raw
        if let bearing { target.bearing = bearing }
        if let pitch { target.pitch = pitch }
        target = clamped(target)
        guard target != raw else { return }
        stopMotion()
        if animated, !UIAccessibility.isReduceMotionEnabled, viewSize.width > 0 {
            motion = .settle(from: raw, to: target, start: CACurrentMediaTime(), duration: 0.4)
            startLink()
        } else {
            raw = target
            if viewSize.width > 0 { crossfade?() }
            jumps += 1
            show(target)
        }
    }

    /// Frames a set of places inside the view, less `padding`, at `pitch` if given (else the
    /// current tilt). Tilted, the frame is refined against the real projection.
    /// `minimumSpan` keeps a few close places from zooming the view in to the street. `focus`,
    /// if given, is kept inside `focusArea` (in view points), away from the edges.
    func fit(_ coordinates: [Coordinate], padding: EdgeInsets = EdgeInsets(), pitch: Double? = nil,
             minimumSpan: Double = LandMapCamera.minimumSpan, focus: Coordinate? = nil, focusArea: CGRect? = nil,
             animated: Bool = true) {
        guard !coordinates.isEmpty else { return }
        guard viewSize.width > 0 else {
            pendingFlight = { [weak self] in
                self?.fit(coordinates, padding: padding, pitch: pitch, minimumSpan: minimumSpan,
                          focus: focus, focusArea: focusArea, animated: false)
            }
            return
        }
        let pts = coordinates.map(LandGrid.point)
        if pts.count == 1 {
            fly(to: coordinates[0], spanKilometres: max(raw.spanKilometres, 12), pitch: pitch, animated: animated)
            return
        }
        // Work in the camera's turned frame, top down, then refine once against the real projection.
        let h = LandGrid.direction(bearing: raw.bearing)
        let right = SIMD2(-h.y, h.x)
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for p in pts {
            let x = simd_dot(p, right), y = simd_dot(p, h)
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
        let w = Double(viewSize.width), hgt = Double(viewSize.height)
        let availW = max(w - Double(padding.leading + padding.trailing), 40)
        let availH = max(hgt - Double(padding.top + padding.bottom), 40)
        let mid = SIMD2((minX + maxX) / 2, (minY + maxY) / 2)
        let mpp = LandGrid.metresPerUnit(gridY: pts.map(\.y).reduce(0, +) / Double(pts.count))
        let unitsAcross = max((maxX - minX) / availW, (maxY - minY) / availH) * w
        var target = raw
        target.spanKilometres = max(unitsAcross * mpp / 1000 * 1.05, LandMapCamera.minimumSpan)
        // Shift the centre so the padded box's centre lands in the middle of the free area.
        let unitsPerPoint = target.spanKilometres * 1000 / mpp / w
        let dx = Double(padding.leading - padding.trailing) / 2 * unitsPerPoint
        let dy = Double(padding.top - padding.bottom) / 2 * unitsPerPoint
        let c = mid - SIMD2(dx, -dy)
        target.center = right * c.x + h * c.y
        if let pitch { target.pitch = pitch }
        target = clamped(target)
        if target.pitch > 1 { target = refined(target, framing: pts, padding: padding, minimumSpan: minimumSpan) }
        if let focus, let focusArea { target = keeping(LandGrid.point(focus), in: focusArea, target) }
        target.spanKilometres = max(target.spanKilometres, minimumSpan)
        target = clamped(target)
        move(to: target, animated: animated)
    }

    /// Nudges span and centre until the places' screen box sits in the padded area, for a
    /// tilted camera where the top-down estimate is off.
    private func refined(_ camera: LandMapCamera, framing pts: [SIMD2<Double>], padding: EdgeInsets,
                         minimumSpan: Double) -> LandMapCamera {
        var cam = camera
        let w = viewSize.width, hgt = viewSize.height
        let avail = CGRect(x: padding.leading, y: padding.top,
                           width: max(w - padding.leading - padding.trailing, 40),
                           height: max(hgt - padding.top - padding.bottom, 40))
        // Places stand on the land, raised by its (exaggerated) height.
        let heights = pts.map { max(field.height($0), 0) }
        func box(_ c: LandMapCamera) -> (LandMapFrame, CGRect)? {
            let f = c.frame(size: viewSize)
            let screen = zip(pts, heights).compactMap { p, h in f.screen(SIMD3(p.x, p.y, h * c.zScale))?.point }
            guard screen.count == pts.count else { return nil }
            let xs = screen.map(\.x), ys = screen.map(\.y)
            return (f, CGRect(x: xs.min()!, y: ys.min()!, width: max(xs.max()! - xs.min()!, 1), height: max(ys.max()! - ys.min()!, 1)))
        }
        for _ in 0..<6 {
            // Size first, about the middle of the view, then slide the box into the open area.
            guard let (_, b) = box(cam) else { break }
            let scale = max(Double(b.width / avail.width), Double(b.height / avail.height))
            cam.spanKilometres = max(cam.spanKilometres * min(max(scale * 1.05, 0.5), 2), minimumSpan)
            cam = clamped(cam)
            let z = heights.reduce(0, +) / Double(heights.count) * cam.zScale
            guard let (f, moved) = box(cam),
                  let a = f.ground(CGPoint(x: moved.midX, y: moved.midY), planeZ: z),
                  let c = f.ground(CGPoint(x: avail.midX, y: avail.midY), planeZ: z) else { break }
            cam.center += a - c
            cam = clamped(cam)
            if abs(scale - 1) < 0.06, hypot(moved.midX - avail.midX, moved.midY - avail.midY) < 8 { break }
        }
        return cam
    }

    /// Slides `camera` the least it takes to bring `point` (on the land) inside `area`.
    private func keeping(_ point: SIMD2<Double>, in area: CGRect, _ camera: LandMapCamera) -> LandMapCamera {
        var cam = camera
        for _ in 0..<3 {
            let f = cam.frame(size: viewSize)
            let z = max(field.height(point), 0) * cam.zScale
            guard let at = f.screen(SIMD3(point.x, point.y, z))?.point else { break }
            let want = CGPoint(x: min(max(at.x, area.minX), area.maxX), y: min(max(at.y, area.minY), area.maxY))
            guard hypot(want.x - at.x, want.y - at.y) > 2,
                  let a = f.ground(at, planeZ: z), let b = f.ground(want, planeZ: z) else { break }
            cam.center += a - b
            cam = clamped(cam)
        }
        return cam
    }

    /// Screen position of a coordinate on the ground; nil off screen or behind a hill.
    func point(for coordinate: Coordinate) -> CGPoint? { projection.point(for: coordinate) }

    private func move(to target: LandMapCamera, animated: Bool) {
        stopMotion()
        if animated, !UIAccessibility.isReduceMotionEnabled, viewSize.width > 0 {
            motion = .flight(Flight(from: raw, to: target, viewWidth: Double(viewSize.width)))
            startLink()
        } else {
            raw = target
            if viewSize.width > 0 { crossfade?() }
            jumps += 1
            show(target)
        }
    }

    // MARK: - View plumbing

    func setViewSize(_ size: CGSize) {
        guard size != viewSize, size.width > 0, size.height > 0 else { return }
        viewSize = size
        raw = clamped(raw)
        show(raw)
        if let pendingFlight {
            self.pendingFlight = nil
            pendingFlight()
        }
    }

    func frame() -> LandMapFrame? {
        guard viewSize.width > 0 else { return nil }
        return camera.frame(size: viewSize)
    }

    private func show(_ cam: LandMapCamera) {
        camera = cam
        updateProjection()
        requestDraw()
    }

    private func updateProjection() {
        projection = LandMapProjection(frame: viewSize.width > 0 ? camera.frame(size: viewSize) : nil, field: field)
    }

    private func requestDraw() { redraw?() }

    /// Stops everything; for the app going to the background.
    func suspend() {
        stopMotion()
    }

    // MARK: - Limits and rubber banding

    private var maximumSpan: Double { LandMapCamera.maximumSpan(for: viewSize) }

    private func clamped(_ c: LandMapCamera) -> LandMapCamera {
        var c = c
        c.spanKilometres = min(max(c.spanKilometres, LandMapCamera.minimumSpan), maximumSpan)
        c.pitch = min(max(c.pitch, 0), LandMapCamera.maximumPitch)
        let b = LandGrid.newZealandBounds
        c.center = simd_clamp(c.center, b.min, b.max)
        c.bearing = c.bearing.truncatingRemainder(dividingBy: 360)
        if c.bearing < 0 { c.bearing += 360 }
        return c
    }

    private static func rubber(_ over: Double, _ dimension: Double) -> Double {
        (1 - 1 / (over * 0.55 / dimension + 1)) * dimension
    }

    /// The raw camera with overshoots pulled back elastically.
    private func banded(_ c: LandMapCamera) -> LandMapCamera {
        var out = c
        let lo = log(LandMapCamera.minimumSpan), hi = log(maximumSpan), l = log(c.spanKilometres)
        if l < lo { out.spanKilometres = exp(lo - Self.rubber(lo - l, 0.35)) }
        if l > hi { out.spanKilometres = exp(hi + Self.rubber(l - hi, 0.35)) }
        if c.pitch < 0 { out.pitch = -Self.rubber(-c.pitch, 12) }
        if c.pitch > LandMapCamera.maximumPitch { out.pitch = LandMapCamera.maximumPitch + Self.rubber(c.pitch - LandMapCamera.maximumPitch, 12) }
        let b = LandGrid.newZealandBounds
        let dim = out.spanKilometres * 1000 / out.metresPerUnit * 0.5
        for axis in 0..<2 {
            if c.center[axis] < b.min[axis] { out.center[axis] = b.min[axis] - Self.rubber(b.min[axis] - c.center[axis], dim) }
            if c.center[axis] > b.max[axis] { out.center[axis] = b.max[axis] + Self.rubber(c.center[axis] - b.max[axis], dim) }
        }
        return out
    }

    // MARK: - Gestures (called by the map view)

    private var gestureStart: LandMapCamera?
    private var anchor: (ground: SIMD2<Double>, z: Double)?

    func beginGesture() {
        stopMotion()
        raw = banded(raw)
        gestureStart = raw
    }

    /// One finger: keep the ground under the finger.
    func pan(at point: CGPoint, began: Bool) {
        if began { beginGesture(); anchor = nil }
        drag(anchorAt: point, transform: nil)
    }

    /// Two fingers: pinch, rotate and move about their centroid.
    func pinchRotate(at centroid: CGPoint, scale: Double, rotation: Double, began: Bool) {
        if began || gestureStart == nil { beginGesture(); anchor = nil }
        guard let start = gestureStart else { return }
        drag(anchorAt: centroid) { c in
            c.spanKilometres = start.spanKilometres / max(scale, 0.01)
            c.bearing = start.bearing - rotation * 180 / .pi
        }
    }

    /// Two fingers dragged up or down together: tilt.
    func tilt(by points: Double, began: Bool) {
        if began || gestureStart == nil { beginGesture() }
        guard let start = gestureStart else { return }
        raw.pitch = start.pitch - points * 0.35
        show(banded(raw))
    }

    private func drag(anchorAt point: CGPoint, transform: ((inout LandMapCamera) -> Void)?) {
        guard viewSize.width > 0 else { return }
        if anchor == nil, let g = raw.frame(size: viewSize).ground(point, field: field) { anchor = (g.point, g.z) }
        transform?(&raw)
        if let a = anchor, let q = raw.frame(size: viewSize).ground(point, planeZ: a.z) {
            raw.center += a.ground - q
        }
        show(banded(raw))
    }

    /// The fingers lifted. `velocity` in points per second for a one-finger pan.
    func endGesture(velocity: CGPoint? = nil, at point: CGPoint? = nil) {
        gestureStart = nil
        defer { anchor = nil }
        if let velocity, let point, let a = anchor, hypot(velocity.x, velocity.y) > 80 {
            let f = raw.frame(size: viewSize)
            let p2 = CGPoint(x: point.x + velocity.x * 0.01, y: point.y + velocity.y * 0.01)
            if let q1 = f.ground(point, planeZ: a.z), let q2 = f.ground(p2, planeZ: a.z) {
                motion = .momentum(velocity: (q1 - q2) * 100)
                startLink()
                return
            }
        }
        settleIfNeeded()
    }

    private func settleIfNeeded() {
        let target = clamped(raw)
        let shown = banded(raw)
        raw = shown
        if target != shown {
            motion = .settle(from: shown, to: target, start: CACurrentMediaTime(), duration: 0.35)
            startLink()
        }
    }

    /// Double tap: in, about the tap. Two-finger tap: out.
    func zoom(by factor: Double, at point: CGPoint) {
        stopMotion()
        var target = raw
        target.spanKilometres = raw.spanKilometres / factor
        target = clamped(target)
        if let g = raw.frame(size: viewSize).ground(point, field: field) {
            // Keep the tapped ground where it is.
            if let q = target.frame(size: viewSize).ground(point, planeZ: g.z) { target.center += g.point - q }
        }
        target = clamped(target)
        if UIAccessibility.isReduceMotionEnabled {
            raw = target
            crossfade?()
            show(target)
        } else {
            motion = .settle(from: raw, to: target, start: CACurrentMediaTime(), duration: 0.3)
            startLink()
        }
    }

    // MARK: - Animation

    private func startLink() {
        guard link == nil else { return }
        let proxy = LinkProxy { [weak self] link in self?.tick(link) }
        let l = CADisplayLink(target: proxy, selector: #selector(LinkProxy.step(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        lastTick = CACurrentMediaTime()
    }

    private func stopMotion() {
        motion = nil
        link?.invalidate()
        link = nil
    }

    private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = min(max(now - lastTick, 0), 1.0 / 30)
        lastTick = now
        switch motion {
        case .momentum(let v):
            raw.center += v * dt
            let decay = exp(-dt * 3.2)
            let nv = v * decay
            let speedPx = simd_length(nv) / (raw.spanKilometres * 1000 / raw.metresPerUnit) * Double(viewSize.width)
            let b = LandGrid.newZealandBounds
            let outside = raw.center.x < b.min.x || raw.center.y < b.min.y || raw.center.x > b.max.x || raw.center.y > b.max.y
            if speedPx < 8 || outside {
                if outside { raw = banded(raw) }
                motion = nil
                show(banded(raw))
                stopMotion()
                settleIfNeeded()
                return
            }
            motion = .momentum(velocity: nv)
            show(banded(raw))
        case .flight(let f):
            let (cam, done) = f.camera(at: CACurrentMediaTime())
            raw = cam
            show(cam)
            if done { stopMotion() }
        case .settle(let from, let to, let start, let duration):
            let t = min((CACurrentMediaTime() - start) / duration, 1)
            let e = 1 - pow(1 - t, 3)
            raw = Self.interpolate(from, to, e)
            show(raw)
            if t >= 1 { stopMotion() }
        case nil:
            stopMotion()
        }
    }

    static func interpolate(_ a: LandMapCamera, _ b: LandMapCamera, _ t: Double) -> LandMapCamera {
        var c = a
        c.center = a.center + (b.center - a.center) * t
        c.spanKilometres = exp(log(a.spanKilometres) + (log(b.spanKilometres) - log(a.spanKilometres)) * t)
        var db = (b.bearing - a.bearing).truncatingRemainder(dividingBy: 360)
        if db > 180 { db -= 360 }
        if db < -180 { db += 360 }
        c.bearing = a.bearing + db * t
        c.pitch = a.pitch + (b.pitch - a.pitch) * t
        return c
    }

    /// A smooth zoom and pan (van Wijk and Nuij): out, across and in on the shortest path in
    /// the space of views.
    private struct Flight {
        let from: LandMapCamera
        let to: LandMapCamera
        let start = CACurrentMediaTime()
        let duration: Double
        let rho = 1.42
        let u1: Double
        let w0: Double
        let w1: Double
        let r0: Double
        let S: Double

        init(from: LandMapCamera, to: LandMapCamera, viewWidth: Double) {
            self.from = from
            self.to = to
            let w0 = from.spanKilometres * 1000 / from.metresPerUnit
            let w1 = to.spanKilometres * 1000 / to.metresPerUnit
            let u1 = simd_distance(from.center, to.center)
            let rho = 1.42
            var r0 = 0.0, S: Double
            if u1 < 1e-6 {
                S = abs(log(w1 / w0)) / rho
            } else {
                let b0 = (w1 * w1 - w0 * w0 + pow(rho, 4) * u1 * u1) / (2 * w0 * rho * rho * u1)
                let b1 = (w1 * w1 - w0 * w0 - pow(rho, 4) * u1 * u1) / (2 * w1 * rho * rho * u1)
                r0 = log(-b0 + sqrt(b0 * b0 + 1))
                let r1 = log(-b1 + sqrt(b1 * b1 + 1))
                S = (r1 - r0) / rho
            }
            self.w0 = w0
            self.w1 = w1
            self.u1 = u1
            self.r0 = r0
            self.S = S
            duration = min(max(0.45 + S * 0.32, 0.45), 2.4)
        }

        func camera(at time: CFTimeInterval) -> (LandMapCamera, Bool) {
            let t = min(max((time - start) / duration, 0), 1)
            // Ease in and out.
            let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
            let s = e * S
            var c = LandMapController.interpolate(from, to, e)
            let w: Double
            let u: Double
            if u1 < 1e-6 {
                w = w0 * exp((w1 < w0 ? -1 : 1) * rho * s)
                u = 0
            } else {
                u = w0 / (rho * rho) * cosh(r0) * tanh(rho * s + r0) - w0 / (rho * rho) * sinh(r0)
                w = w0 * cosh(r0) / cosh(rho * s + r0)
            }
            if u1 > 1e-6 { c.center = from.center + (to.center - from.center) * (u / u1) }
            c.spanKilometres = w * c.metresPerUnit / 1000
            if t >= 1 { c = to }
            return (c, t >= 1)
        }
    }
}

/// CADisplayLink needs an Objective-C target; this one forwards to a closure.
private final class LinkProxy: NSObject {
    let action: (CADisplayLink) -> Void
    init(_ action: @escaping (CADisplayLink) -> Void) { self.action = action }
    @objc func step(_ link: CADisplayLink) { action(link) }
}

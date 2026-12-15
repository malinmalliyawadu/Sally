import Foundation
import SallyCore
import simd

/// Where a poster is drawn from: the camera, the exaggeration, and where the disc sits.
nonisolated struct PosterView: Hashable, Sendable, Codable {
    /// Eye in grid units (x, y) and metres above sea level.
    var eyeX: Double
    var eyeY: Double
    var eyeMetres: Double
    var bearing: Double
    /// Degrees above the horizontal; negative looks down.
    var pitch: Double
    var verticalFOV: Double
    var exaggeration: Double
    /// Metres per grid unit at the subject, for heights and curvature.
    var metresPerUnit: Double
    var score: Double
    var notes: String
    /// Where the four aerial distance steps fall, in km, so that the visible land divides into
    /// five layers of about equal area. Empty: use a default spacing.
    var mistKm: [Double] = []

    func camera() -> LandCamera {
        let zs = exaggeration / metresPerUnit
        return LandCamera(eye: SIMD3(eyeX, eyeY, eyeMetres * zs), bearing: bearing, pitch: pitch,
                          verticalFOV: verticalFOV, zScale: zs)
    }

    /// Where something in the sky at an azimuth and altitude lands on the frame (fractions from
    /// the top left), or nil behind the camera.
    func skyPoint(azimuth: Double, altitude: Double, aspect: Double) -> SIMD2<Double>? {
        let cam = camera()
        let v = LandLight.vector(azimuth: azimuth, altitude: altitude)
        // The sky is not exaggerated: aim along the true direction.
        return cam.project(cam.eye + v * 1e6, aspect: aspect)
    }
}

/// Picks the viewpoint for a poster of any place in New Zealand, with no hand tuning.
///
/// Candidates come from a ring of bearings around the subject, from lines toward the most
/// striking landforms within about 80 km (peaks.json, ranked by their local prominence), and
/// from bearings into a low sun. For each eye position, bearing and lens it casts a fan of
/// ground rays (one per screen column) once, then judges every eye height and exaggeration
/// from those samples. It wants: the tallest land rising well above the horizon line (12 % of
/// the frame at least, more where there are real hills) without crossing the title's text;
/// several overlapping layers; water in the middle distance; the subject in view; the low sun
/// in frame and half behind a ridge. It avoids a camera in a hill, a wall of land, a flat empty
/// foreground and a lopsided horizon. Deterministic.
nonisolated struct PosterComposer: Sendable {
    let field: LandField
    /// Named peaks: grid x, grid y, elevation in metres.
    let peaks: [SIMD3<Double>]

    init(field: LandField, peaks: [LandPeak] = []) {
        self.field = field
        self.peaks = peaks.map { p in
            let g = LandGrid.point(Coordinate(lat: p.lat, lon: p.lon))
            return SIMD3(g.x, g.y, p.ele)
        }
    }

    struct Request: Hashable, Sendable {
        var subject: SIMD2<Double>
        /// Width over height of the poster.
        var aspect: Double
        /// Where the skyline sits, as a fraction of the height from the top.
        var horizon: Double
        var light: LandLight
        /// Where the interface panel begins, as a fraction of the height; nothing below shows.
        var floor: Double = 1
        /// A near hill (with its road) covers the bottom of the visible land.
        var nearHill = false

        init(subject: SIMD2<Double>, aspect: Double, horizon: Double, light: LandLight, floor: Double = 1, nearHill: Bool = false) {
            self.subject = subject
            self.aspect = aspect
            self.horizon = horizon
            self.light = light
            self.floor = floor
            self.nearHill = nearHill
        }
    }

    /// The part of the right edge where land may rise above the title zone (titles are set
    /// from the left and do not reach it).
    static let titleFreeX = 0.72
    /// How much of the height above the floor the near hill and plants cover.
    static let nearCover = 0.075

    // Angle bins: what is seen first at each elevation angle, in tan space for speed.
    private static let binLow = -50.0
    private static let binHigh = 30.0
    private static let binStep = 0.5
    private static let binCount = Int((binHigh - binLow) / binStep)
    private static let binTan: [Double] = (0..<binCount).map { tan((binLow + (Double($0) + 0.5) * binStep) * .pi / 180) }
    private static let curvature = 1 / (2 * 6_371_000 * 1.15)

    private struct Group {
        var eye: SIMD2<Double>
        var ground: Double
        var bearing: Double
        var hfov: Double
        var fromSubject: Bool
        var distanceKm: Double
        /// A landform this view was aimed at.
        var target: SIMD3<Double>?
        /// Standing over water in steep country: the calmest near layer there is.
        var overWater = false
    }

    /// Ground samples along one screen column.
    private struct Column {
        var dist: [Double] = []
        var height: [Double] = []
        var water: [Bool] = []
    }

    func compose(_ r: Request) -> PosterView {
        let mpp = LandGrid.metresPerUnit(gridY: r.subject.y)
        let local = relief(around: r.subject, metresPerUnit: mpp)
        let baseExag = Self.exaggeration(relief: local.relief)
        let targets = landforms(near: r.subject, mpp: mpp)
        let hills = local.relief > 260 || targets.contains { $0.prominence > 350 }
        let tall = r.aspect < 0.6
        let hfovs: [Double] = tall ? [10, 15, 22] : [18, 26, 38]
        // Steep, close country (fiords, the Alps) is drawn true: exaggerating cliffs makes
        // overhangs. Flat coasts may go up to 4x so they still have a skyline.
        let steep = local.relief > 900
        let flat = local.relief < 500
        let exags: [Double] = Array(Set([baseExag, min(baseExag * 1.5, 4.0)] + (flat ? [4.0] : []) + (steep ? [1.0] : []))).sorted()
        // In steep country stand 3 to 8 km back, never at the foot of a cliff.
        let backs: [Double] = steep ? [3, 5, 8, 16] : [0, 3, 8, 16, 28]

        var groups: [Group] = []
        func behind(_ bearing: Double, km: Double, from origin: SIMD2<Double>, target: SIMD3<Double>? = nil, lenses: [Double]? = nil) {
            let dir = LandGrid.direction(bearing: bearing)
            let eye = origin - dir * (km * 1000 / mpp)
            let ground = clearanceGround(at: eye, mpp: mpp, steep: steep)
            let dk = simd_distance(eye, r.subject) * mpp / 1000
            for hfov in lenses ?? hfovs {
                groups.append(Group(eye: eye, ground: ground, bearing: bearing, hfov: hfov, fromSubject: km == 0 && origin == r.subject,
                                    distanceKm: dk, target: target, overWater: steep && field.isWater(eye.x, eye.y)))
            }
        }
        for bi in 0..<24 {
            let b = Double(bi) * 15
            for km in backs { behind(b, km: km, from: r.subject) }
        }
        // Into the low sun, or toward the moon, with a wider lens as well so the disc fits under the title.
        if r.light.mood != .day, let disc = r.light.disc {
            let wide = hfovs + [tall ? 30 : 50]
            for db in r.light.mood == .night ? [-12.0, -7, 0, 7] : [-7.0, 0, 7] {
                for km in steep ? [4.0, 8, 12] : [0.0, 4, 12] { behind(disc.azimuth + db, km: km, from: r.subject, lenses: wide) }
            }
        }
        for t in targets {
            let tp = SIMD2(t.point.x, t.point.y)
            let b = LandGrid.bearing(of: tp - r.subject)
            for km in steep ? [4.0, 7, 10] : [0.0, 4, 10] { behind(b, km: km, from: r.subject, target: t.point) }
            let d = simd_distance(tp, r.subject) * mpp / 1000
            if d > 28 {
                for km in [14.0, 24] { behind(b, km: km, from: tp, target: t.point) }
            }
        }

        // Every group on its own core: each casts its own rays and judges its own heights.
        let candidates = groups
        var scored: [(score: Double, group: Int, agl: Double, exag: Double)] = Self.parallelMap(candidates.count) { gi in
            let g = candidates[gi]
            let cols = cast(g, columns: 9, mpp: mpp, aspect: r.aspect)
            var found: [(score: Double, group: Int, agl: Double, exag: Double)] = []
            for agl in g.fromSubject ? [25.0, 120, 400] : [35.0, 150, 450, 1000] {
                for e in exags {
                    if let v = evaluate(g, columns: cols, eyeMetres: g.ground + agl, exag: e, baseExag: baseExag, hills: hills,
                                        request: r, mpp: mpp, local: local, detail: false) {
                        found.append((v.score, gi, agl, e))
                    }
                }
            }
            return found
        }.flatMap { $0 }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : ($0.group, $0.agl, $0.exag) < ($1.group, $1.agl, $1.exag) }

        // Refine the best few with more columns and small nudges, each nudge on its own core,
        // then keep the first best in the order they were listed.
        var nudges: [(group: Group, agl: Double, exag: Double)] = []
        var tried = Set<Int>()
        for s in scored where !tried.contains(s.group) {
            tried.insert(s.group)
            if tried.count > 6 { break }
            let g = groups[s.group]
            for db in [-4.0, 0, 4] {
                for dk in [0.8, 1.0, 1.25] where !(g.fromSubject && dk != 1) {
                    var n = g
                    n.bearing = g.bearing + db
                    if !g.fromSubject && dk != 1 {
                        let dir = LandGrid.direction(bearing: g.bearing)
                        let origin = g.eye + dir * (g.distanceKm * 1000 / mpp)
                        n.eye = origin - dir * (g.distanceKm * dk * 1000 / mpp)
                        n.ground = clearanceGround(at: n.eye, mpp: mpp, steep: steep)
                        n.overWater = g.overWater && field.isWater(n.eye.x, n.eye.y)
                    }
                    nudges.append((n, s.agl, s.exag))
                }
            }
        }
        let nudged = nudges
        let refined: [(view: PosterView, cols: [Column])?] = Self.parallelMap(nudged.count) { i in
            let (n, agl0, exag) = nudged[i]
            let cols = cast(n, columns: 25, mpp: mpp, aspect: r.aspect)
            var top: PosterView?
            for agl in [agl0 * 0.7, agl0, agl0 * 1.4] {
                if let v = evaluate(n, columns: cols, eyeMetres: n.ground + agl, exag: exag, baseExag: baseExag, hills: hills,
                                    request: r, mpp: mpp, local: local, detail: true),
                   v.score > (top?.score ?? -.infinity) {
                    top = v
                }
            }
            return top.map { ($0, cols) }
        }
        var best: (PosterView, [Column])?
        for case let (view, cols)? in refined where view.score > (best?.0.score ?? -.infinity) {
            best = (view, cols)
        }
        guard let (chosen, cols) = best else { return fallback(r, exag: baseExag, mpp: mpp) }
        var view = chosen
        view.mistKm = mistSteps(view, columns: cols, request: r)
        return view
    }

    /// `body` for each of `0..<count`, spread across the cores, results in order.
    private static func parallelMap<T: Sendable>(_ count: Int, _ body: @Sendable (Int) -> T) -> [T] {
        let out = Slots<T>(count)
        DispatchQueue.concurrentPerform(iterations: count) { i in out.put(body(i), at: i) }
        return out.values
    }

    /// One slot per iteration of `parallelMap`: each is written by exactly one thread, and
    /// read only after all of them have finished.
    private final class Slots<T>: @unchecked Sendable {
        private let slots: UnsafeMutableBufferPointer<T?>

        init(_ count: Int) {
            slots = .allocate(capacity: count)
            slots.initialize(repeating: nil)
        }

        deinit {
            slots.deinitialize()
            slots.deallocate()
        }

        func put(_ value: T, at i: Int) { slots[i] = value }
        var values: [T] { slots.map { $0! } }
    }

    /// A plain view south over the subject, for when nothing scores (open sea).
    private func fallback(_ r: Request, exag: Double, mpp: Double) -> PosterView {
        let tanH = tan(30.0 * .pi / 360)
        let vfov = 2 * atan(tanH / r.aspect) * 180 / .pi
        let tanV = tan(vfov * .pi / 360)
        let pitch = -atan((0.5 - r.horizon) * 2 * tanV) * 180 / .pi
        return PosterView(eyeX: r.subject.x, eyeY: r.subject.y, eyeMetres: 120, bearing: 180, pitch: pitch,
                          verticalFOV: vfov, exaggeration: exag, metresPerUnit: mpp, score: -100, notes: "fallback")
    }

    // MARK: - Terrain summaries

    private struct Local { var relief: Double; var waterNear: Double; var maxHeight: Double }

    /// Relief and water within about 30 km.
    private func relief(around p: SIMD2<Double>, metresPerUnit mpp: Double) -> Local {
        var hs: [Float] = []
        var water = 0, n = 0
        let step = 1500 / mpp
        let r = 20
        for j in -r...r {
            for i in -r...r where i * i + j * j <= r * r {
                let x = p.x + Double(i) * step, y = p.y + Double(j) * step
                n += 1
                if field.isWater(x, y) { water += 1; continue }
                hs.append(field.heightFast(x, y))
            }
        }
        guard hs.count > 8 else { return Local(relief: 0, waterNear: Double(water) / Double(max(n, 1)), maxHeight: 0) }
        hs.sort()
        let lo = Double(hs[hs.count / 20]), hi = Double(hs[hs.count * 97 / 100])
        return Local(relief: hi - lo, waterNear: Double(water) / Double(n), maxHeight: Double(hs.last ?? 0))
    }

    /// Flat places get more exaggeration so they still have a skyline; big relief gets less,
    /// so Fiordland does not become a wall. Views may raise it further, up to 4.
    static func exaggeration(relief: Double) -> Double {
        min(3.0, max(1.15, 1 + 620 / (relief + 170)))
    }

    private struct Landform { var point: SIMD3<Double>; var prominence: Double }

    /// The most striking named peaks within about 80 km, by prominence over their
    /// surroundings and nearness, at clearly different bearings.
    private func landforms(near p: SIMD2<Double>, mpp: Double) -> [Landform] {
        let reach = 80_000 / mpp
        var found: [(value: Double, form: Landform)] = []
        for k in peaks {
            let q = SIMD2(k.x, k.y)
            let d = simd_distance(q, p)
            guard d < reach, d * mpp > 1500 else { continue }
            var low = k.z
            for ring in [4000.0, 9000.0] {
                for a in 0..<10 {
                    let ang = Double(a) * .pi / 5
                    let s = q + SIMD2(cos(ang), sin(ang)) * (ring / mpp)
                    low = min(low, field.isWater(s.x, s.y) ? 0 : Double(field.heightFast(s.x, s.y)))
                }
            }
            let prominence = k.z - low
            guard prominence > 150 else { continue }
            let value = prominence / (1 + d * mpp / 35_000)
            found.append((value, Landform(point: k, prominence: prominence)))
        }
        found.sort { $0.value > $1.value }
        var chosen: [Landform] = []
        for f in found {
            let b = LandGrid.bearing(of: SIMD2(f.form.point.x, f.form.point.y) - p)
            if chosen.contains(where: { angleBetween(LandGrid.bearing(of: SIMD2($0.point.x, $0.point.y) - p), b) < 25 }) { continue }
            chosen.append(f.form)
            if chosen.count == 3 { break }
        }
        return chosen
    }

    /// The height the eye stands above: clear of the hills around it, with room to spare in
    /// steep country, where the sampled field can miss a cliff top between samples.
    private func clearanceGround(at p: SIMD2<Double>, mpp: Double, steep: Bool) -> Double {
        if steep {
            return max(clearance(at: p, radiusUnits: 1800 / mpp, n: 8), clearance(at: p, radiusUnits: 400 / mpp, n: 4) + 60, 0) + 120
        }
        return max(clearance(at: p, radiusUnits: 1200 / mpp), clearance(at: p, radiusUnits: 300 / mpp) + 40, 0)
    }

    /// Highest ground within a radius, so the eye clears nearby hills.
    private func clearance(at p: SIMD2<Double>, radiusUnits: Double, n: Int = 3) -> Double {
        var m: Float = 0
        for j in -n...n {
            for i in -n...n {
                m = max(m, field.heightFast(p.x + Double(i) * radiusUnits / Double(n), p.y + Double(j) * radiusUnits / Double(n)))
            }
        }
        return Double(m)
    }

    private func angleBetween(_ a: Double, _ b: Double) -> Double {
        let d = abs((a - b).truncatingRemainder(dividingBy: 360))
        return d > 180 ? 360 - d : d
    }

    // MARK: - Casting

    /// One ground ray per column, sampled once; heights carry the earth's curvature.
    private func cast(_ g: Group, columns: Int, mpp: Double, aspect: Double) -> [Column] {
        let tanH = tan(g.hfov * .pi / 360)
        let base = LandGrid.direction(bearing: g.bearing)
        let right = SIMD2(-base.y, base.x)
        return field.withSamples { field in
            var out: [Column] = []
            out.reserveCapacity(columns)
            for k in 0..<columns {
                let s = (Double(k) + 0.5) / Double(columns) * 2 - 1
                let dir = simd_normalize(base + right * (s * tanH))
                var c = Column()
                c.dist.reserveCapacity(200); c.height.reserveCapacity(200); c.water.reserveCapacity(200)
                var dist = 50.0
                while dist < 120_000 {
                    let p = g.eye + dir * (dist / mpp)
                    let w = field.isWater(p.x, p.y)
                    let h = (w ? 0 : Double(field.heightFast(p.x, p.y))) - dist * dist * Self.curvature
                    c.dist.append(dist); c.height.append(h); c.water.append(w)
                    dist += max(75, dist * 0.024)
                }
                out.append(c)
            }
            return out
        }
    }

    // MARK: - Judging a frame

    private func evaluate(_ g: Group, columns cols: [Column], eyeMetres eyeZ: Double, exag: Double, baseExag: Double, hills: Bool,
                          request r: Request, mpp: Double, local: Local, detail: Bool) -> PosterView? {
        let n = cols.count
        let tanH = tan(g.hfov * .pi / 360)
        let tanV = tanH / r.aspect
        let vfov = 2 * atan(tanV) * 180 / .pi

        // Close slopes may not be exaggerated past about 45 degrees: beyond that a cliff
        // turns into an overhang. Their true steepness is always allowed.
        if exag > 1, local.relief > 900 {
            var steepest = 0.0
            for c in cols {
                var i = 1
                while i < c.dist.count, c.dist[i] < 8000 {
                    steepest = max(steepest, abs(c.height[i] - c.height[i - 1]) / (c.dist[i] - c.dist[i - 1]))
                    i += 1
                }
            }
            if steepest * exag > 1.6 { return nil }
        }

        // Skyline per column, as the steepest slope seen.
        var skySlope = [Double](repeating: -10, count: n)
        var skyDist = [Double](repeating: 0, count: n)
        for k in 0..<n {
            let c = cols[k]
            var best = -10.0, bd = 0.0
            for i in 0..<c.dist.count {
                let s = (c.height[i] - eyeZ) * exag / c.dist[i]
                if s > best { best = s; bd = c.dist[i] }
            }
            skySlope[k] = best; skyDist[k] = bd
        }
        let skyline = skySlope.map { atan($0) * 180 / .pi }
        let sorted = skyline.sorted()
        let low = sorted[n * 3 / 10]
        let skyRise = atan((0.5 - r.horizon) * 2 * tanV) * 180 / .pi
        let pitch = low - skyRise
        func screenY(_ angle: Double) -> Double { 0.5 - tan((angle - pitch) * .pi / 180) / (2 * tanV) }
        let bottomAngle = pitch - atan(tanV) * 180 / .pi

        var score = 0.0
        var notes: [String] = []
        // Only the views that are refined keep their notes; the rest are only scored.
        func note(_ text: @autoclosure () -> String) { if detail { notes.append(text()) } }
        let titleBottom = Double(LandLight.titleZoneBottom(horizon: CGFloat(r.horizon)))
        let ys = skyline.map(screenY)

        // Drama: the tallest land on the skyline, measured up from the horizon line.
        let yTop = ys.min() ?? r.horizon
        let rise = r.horizon - yTop
        let want = hills ? 0.24 : 0.15
        score += 4.2 * min(rise / want, 1.15)
        if rise < 0.12 { score -= (0.12 - rise) * 100 }
        var wiggle = 0.0
        for i in 1..<n { wiggle += abs(ys[i] - ys[i - 1]) }
        score += min(wiggle / 0.3, 1) * 0.7
        note(String(format: "rise %.2f", rise))

        // Open sky for the title: the land stays under its text, except at the right edge.
        for k in 0..<n {
            let x = (Double(k) + 0.5) / Double(n)
            let limit = x < Self.titleFreeX ? titleBottom + 0.012 : 0.11
            if ys[k] < limit { score -= 2 + (limit - ys[k]) / 0.04 * 3 }
        }
        // A lopsided horizon reads as a tilt.
        let third = max(n / 3, 1)
        func median(_ a: ArraySlice<Double>) -> Double { let s = a.sorted(); return s[s.count / 2] }
        let tilt = abs(median(ys.prefix(third)) - median(ys.suffix(third)))
        if tilt > 0.08 { score -= (tilt - 0.08) / 0.05 * 1.0 }

        // What fills the visible land, bin by bin (in tan space).
        let zoneBottom = r.floor - (r.nearHill ? Self.nearCover : 0)
        var snowNear = 0
        var landBins = 0, waterBins = 0, nearBins = 0, layers = 0, footLayers = 0, footBins = 0, footWater = 0
        let footTop = r.horizon + (zoneBottom - r.horizon) * 0.5
        let lowTan = tan(bottomAngle * .pi / 180)
        // Read through a raw buffer: a shared array here is touched from every core at once.
        Self.binTan.withUnsafeBufferPointer { binTan in
            for k in 0..<n {
                let c = cols[k]
                var next = 0
                while next < Self.binCount && binTan[next] < lowTan { next += 1 }
                var best = -10.0
                var previous = 0.0
                for i in 0..<c.dist.count {
                    let s = (c.height[i] - eyeZ) * exag / c.dist[i]
                    guard s > best else { continue }
                    best = s
                    while next < Self.binCount && binTan[next] <= s {
                        let angle = Self.binLow + (Double(next) + 0.5) * Self.binStep
                        next += 1
                        let y = screenY(angle)
                        guard y < zoneBottom else { continue }
                        let d = c.dist[i]
                        let foot = y > footTop
                        landBins += 1
                        if c.water[i] { waterBins += 1; if foot { footWater += 1 } }
                        if d < 1500 { nearBins += 1 }
                        if foot { footBins += 1 }
                        if d < 6000, c.height[i] > 1900 { snowNear += 1 }
                        if previous > 0, d > previous * 1.45, d - previous > 400 {
                            layers += 1
                            if foot { footLayers += 1 }
                        }
                        previous = d
                    }
                }
            }
        }
        guard landBins > 0 else { return nil }
        let layerCount = Double(layers) / Double(n)
        score += min(layerCount / 3, 1.4) * 1.8
        if layerCount < 1 { score -= (1 - layerCount) * 3 }
        note(String(format: "layers %.1f", layerCount))
        let waterFraction = Double(waterBins) / Double(landBins)
        if local.waterNear > 0.02 {
            let w = waterFraction
            score += (w < 0.25 ? w / 0.25 : max(0, 1 - (w - 0.25) / 0.45)) * 1.2
        } else {
            score += min(waterFraction / 0.2, 1) * 0.8
        }
        if waterFraction > 0.6 { score -= (waterFraction - 0.6) * 5 }

        // A wall of land: the skyline right in front of the camera.
        let nearSkyline = Double(skyDist.filter { $0 < 5000 }.count) / Double(n)
        if nearSkyline > 0.15 { score -= (nearSkyline - 0.15) * 14 }
        if g.overWater { score += 1.0 }
        let nearShare = Double(nearBins) / Double(landBins)
        if nearShare > 0.25 { score -= (nearShare - 0.25) * 10 }
        note(String(format: "wall %.2f near %.2f", nearSkyline, nearShare))

        // An empty foreground: no layers and no water across the bottom of the visible land.
        let footInterest = Double(footLayers) / Double(n) + Double(footWater) / Double(max(footBins, 1)) * 2
        if footInterest < 0.4 { score -= (0.4 - footInterest) * 2 }
        // Standing up on the ice: a near snowfield is one pale slab.
        score -= Double(snowNear) / Double(landBins) * 6

        // The subject in view, or the view from it; the landform it was aimed at.
        if g.fromSubject {
            score += 0.7
        } else if let a = angleTo(SIMD3(r.subject.x, r.subject.y, Double(field.heightFast(r.subject.x, r.subject.y))), from: g, eyeZ: eyeZ, exag: exag, mpp: mpp) {
            let x = 0.5 + a.x / (2 * tanH), y = screenY(a.y)
            if x > 0.12, x < 0.88, y > r.horizon - 0.04, y < zoneBottom { score += 1.3 }
        }
        if let t = g.target, let a = angleTo(t, from: g, eyeZ: eyeZ, exag: exag, mpp: mpp) {
            let x = 0.5 + a.x / (2 * tanH)
            if x > 0.15, x < 0.9, screenY(a.y) < r.horizon { score += 0.8 }
        }

        // Light: face the low sun, ideally with the disc half behind a ridge.
        let view = PosterView(eyeX: g.eye.x, eyeY: g.eye.y, eyeMetres: eyeZ, bearing: g.bearing, pitch: pitch,
                              verticalFOV: vfov, exaggeration: exag, metresPerUnit: mpp, score: 0, notes: "")
        let light = r.light
        let offAxis = angleBetween(g.bearing, light.sunAzimuth)
        switch light.mood {
        case .golden, .dusk, .dawn:
            let rh = LandPainter.discRadius(light: light) * r.aspect
            if let disc = light.disc, let p = view.skyPoint(azimuth: disc.azimuth, altitude: disc.altitude, aspect: r.aspect),
               p.x > 0.14, p.x < 0.86, p.y - rh > titleBottom + 0.01, p.y < r.horizon + 0.02 {
                score += 4.8
                let k = min(max(Int(p.x * Double(n)), 0), n - 1)
                score += 1.0 * max(0, 1 - abs(ys[k] - p.y) / rh)
                note("sun")
            } else {
                score += sin(offAxis * .pi / 180) * 0.4
            }
        case .day:
            score += (1 - cos(offAxis * .pi / 180)) / 2 * 0.5
        case .night:
            // The whole moon in frame: under the title, or beside it at the right edge.
            let mr = LandPainter.discRadius(light: light)
            if let disc = light.disc, let p = view.skyPoint(azimuth: disc.azimuth, altitude: disc.altitude, aspect: r.aspect),
               p.x > 0.14, p.x + mr < 0.96, p.y < r.horizon - 0.02,
               p.y - mr * r.aspect > titleBottom + 0.01 || (p.x - mr > Self.titleFreeX && p.y - mr * r.aspect > 0.12) {
                score += 4.8
                note("moon")
            }
        }
        // Keep the true outline as far as the drama allows; a whisper for nearer views.
        score -= (exag / baseExag - 1) * 1.2
        score -= g.distanceKm / 150
        _ = detail

        var v = view
        v.score = score
        v.notes = notes.joined(separator: ", ")
        return v
    }

    /// Azimuth offset (as tan across the view) and elevation angle of a point, or nil when a
    /// ridge hides it or it is behind.
    private func angleTo(_ q: SIMD3<Double>, from g: Group, eyeZ: Double, exag: Double, mpp: Double) -> SIMD2<Double>? {
        let to = SIMD2(q.x, q.y) - g.eye
        let du = simd_length(to)
        guard du > 1 else { return nil }
        let base = LandGrid.direction(bearing: g.bearing)
        let right = SIMD2(-base.y, base.x)
        let along = simd_dot(to, base)
        guard along > 0 else { return nil }
        let d = du * mpp
        let h = q.z - d * d * Self.curvature
        let slope = (h - eyeZ) * exag / d
        for i in 1..<24 {
            let f = Double(i) / 24
            let p = g.eye + to * f
            let dd = d * f
            let hh = Double(field.heightFast(p.x, p.y)) - dd * dd * Self.curvature
            if (hh - eyeZ) * exag / dd > slope + 0.004 { return nil }
        }
        return SIMD2(simd_dot(to, right) / along, atan(slope) * 180 / .pi)
    }

    /// Distance steps that split the visible land into five layers of about equal area.
    private func mistSteps(_ v: PosterView, columns cols: [Column], request r: Request) -> [Double] {
        let tanV = tan(v.verticalFOV * .pi / 360)
        let zoneBottom = r.floor - (r.nearHill ? Self.nearCover : 0)
        var ds: [Double] = []
        let lowTan = tan((v.pitch - atan(tanV) * 180 / .pi) * .pi / 180)
        for c in cols {
            var next = 0
            while next < Self.binCount && Self.binTan[next] < lowTan { next += 1 }
            var best = -10.0
            for i in 0..<c.dist.count {
                let s = (c.height[i] - v.eyeMetres) * v.exaggeration / c.dist[i]
                guard s > best else { continue }
                best = s
                while next < Self.binCount && Self.binTan[next] <= s {
                    let angle = Self.binLow + (Double(next) + 0.5) * Self.binStep
                    next += 1
                    let y = 0.5 - tan((angle - v.pitch) * .pi / 180) / (2 * tanV)
                    if y < zoneBottom { ds.append(c.dist[i] / 1000) }
                }
            }
        }
        guard ds.count > 20 else { return [] }
        ds.sort()
        var out: [Double] = []
        var last = 0.0
        for q in [0.2, 0.4, 0.6, 0.8] {
            var d = ds[min(Int(Double(ds.count) * q), ds.count - 1)]
            d = max(d, last * 1.25, 0.6)
            out.append(d)
            last = d
        }
        return out
    }
}

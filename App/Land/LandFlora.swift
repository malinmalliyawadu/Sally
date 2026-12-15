import CoreGraphics
import Foundation

/// The near layer of a poster, like the trees the 1930s posters framed their views with: New
/// Zealand plants drawn as flat silhouettes in deep ink with one lit tone, generated in code.
///
/// Every plant is drawn standing at the origin, growing up (toward negative y), `height` tall,
/// lit from the right when `litRight`. A seed varies the details.
nonisolated enum LandFlora {
    enum Plant: String, Codable, CaseIterable, Sendable {
        case cabbageTree, ponga, fern, flax, tussock, pohutukawa, nikau

        /// Tall plants may stand beside the title, at the right edge.
        var isTall: Bool { [.cabbageTree, .ponga, .nikau, .pohutukawa].contains(self) }
        /// Width over height of the drawing, roughly.
        var spread: Double {
            switch self {
            case .cabbageTree: 0.62
            case .ponga: 0.95
            case .fern: 1.3
            case .flax: 0.9
            case .tussock: 1.5
            case .pohutukawa: 1.45
            case .nikau: 0.75
            }
        }
    }

    /// The paths for one plant: the deep ink body, the lit tone over it, and flowers (only the
    /// pohutukawa's and the flax's), which take their own ink.
    struct Drawing {
        var dark = CGMutablePath()
        var lit = CGMutablePath()
        var flowers = CGMutablePath()
    }

    static func draw(_ plant: Plant, height h: Double, litRight: Bool, seed: Int) -> Drawing {
        var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 2_654_435_761 &+ 97))
        var d = Drawing()
        let side: Double = litRight ? 1 : -1
        switch plant {
        case .cabbageTree: cabbageTree(&d, h: h, side: side, rng: &rng)
        case .ponga: ponga(&d, h: h, side: side, rng: &rng)
        case .fern: groundFern(&d, h: h, side: side, rng: &rng)
        case .flax: flax(&d, h: h, side: side, rng: &rng)
        case .tussock: tussock(&d, h: h, side: side, rng: &rng)
        case .pohutukawa: pohutukawa(&d, h: h, side: side, rng: &rng)
        case .nikau: nikau(&d, h: h, side: side, rng: &rng)
        }
        return d
    }

    // MARK: - Primitives

    /// Adds a closed polygon, always wound the same way, so overlapping pieces of one ink fill
    /// as a union under the non-zero rule.
    private static func polygon(_ path: CGMutablePath, _ pts: [CGPoint]) {
        guard pts.count > 2 else { return }
        var area = 0.0
        for i in 0..<pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            area += a.x * b.y - b.x * a.y
        }
        let ordered = area < 0 ? pts.reversed() : pts
        path.move(to: ordered[0])
        for q in ordered.dropFirst() { path.addLine(to: q) }
        path.closeSubpath()
    }

    private static func ellipse(_ path: CGMutablePath, _ r: CGRect) {
        let n = 28
        polygon(path, (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            return CGPoint(x: r.midX + cos(a) * r.width / 2, y: r.midY + sin(a) * r.height / 2)
        })
    }

    /// A point along a bent line: starts at `p` heading at `angle` (radians, 0 up, positive
    /// clockwise toward the right), sagging by `droop` (a fraction of the length) at the end.
    private static func bent(_ p: CGPoint, angle: Double, length: Double, droop: Double, t: Double) -> CGPoint {
        CGPoint(x: p.x + sin(angle) * length * t,
                y: p.y - cos(angle) * length * t + droop * length * t * t)
    }

    private static func tangent(angle: Double, length: Double, droop: Double, t: Double) -> CGVector {
        let dx = sin(angle) * length, dy = -cos(angle) * length + 2 * droop * length * t
        let n = max(hypot(dx, dy), 1e-9)
        return CGVector(dx: dx / n, dy: dy / n)
    }

    /// A tapered blade along a bent line: widest at `widest` of its length, pointed at the tip.
    private static func blade(_ path: CGMutablePath, from p: CGPoint, angle: Double, length: Double, width: Double,
                              droop: Double, widest: Double = 0.3, baseWidth: Double? = nil, steps: Int = 14) {
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let c = bent(p, angle: angle, length: length, droop: droop, t: t)
            let tg = tangent(angle: angle, length: length, droop: droop, t: t)
            let profile: Double
            if t < widest {
                let b = (baseWidth ?? width * 0.55) / width
                profile = b + (1 - b) * sin(t / widest * .pi / 2)
            } else {
                profile = pow(cos((t - widest) / (1 - widest) * .pi / 2), 0.9)
            }
            let w = width * 0.5 * profile
            left.append(CGPoint(x: c.x - tg.dy * w, y: c.y + tg.dx * w))
            right.append(CGPoint(x: c.x + tg.dy * w, y: c.y - tg.dx * w))
        }
        polygon(path, left + right.reversed())
    }

    /// A tapered limb from a to b with a slight bow.
    private static func limb(_ path: CGMutablePath, from a: CGPoint, to b: CGPoint, w0: Double, w1: Double, bow: Double) {
        let steps = 10
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(hypot(dx, dy), 1e-9)
        let nx = -dy / len, ny = dx / len
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let off = sin(t * .pi) * bow * len
            let c = CGPoint(x: a.x + dx * t + nx * off, y: a.y + dy * t + ny * off)
            let w = (w0 + (w1 - w0) * t) / 2
            left.append(CGPoint(x: c.x + nx * w, y: c.y + ny * w))
            right.append(CGPoint(x: c.x - nx * w, y: c.y - ny * w))
        }
        polygon(path, left + right.reversed())
        // Round ends so joints read as one piece.
        ellipse(path, CGRect(x: b.x - w1 / 2, y: b.y - w1 / 2, width: w1, height: w1))
        ellipse(path, CGRect(x: a.x - w0 / 2, y: a.y - w0 / 2, width: w0, height: w0))
    }

    /// A fern frond: an arching stalk with leaflets along both sides, longest in the middle.
    private static func frond(_ path: CGMutablePath, from p: CGPoint, angle: Double, length: Double, droop: Double,
                              leaflet: Double, pairs: Int, leafletAngle: Double = 1.05, leafletDroop: Double = 0.15,
                              leafletWidth: Double = 0.36) {
        blade(path, from: p, angle: angle, length: length, width: length * 0.022, droop: droop, widest: 0.05,
              baseWidth: length * 0.024, steps: 18)
        for i in 0..<pairs {
            let t = 0.1 + 0.88 * Double(i) / Double(pairs)
            let c = bent(p, angle: angle, length: length, droop: droop, t: t)
            let tg = tangent(angle: angle, length: length, droop: droop, t: t)
            let along = atan2(tg.dx, -tg.dy)
            let size = leaflet * pow(sin(.pi * min(t * 1.08, 1)), 0.75) * (1 - 0.35 * t)
            guard size > leaflet * 0.06 else { continue }
            for s in [-1.0, 1.0] {
                blade(path, from: c, angle: along + s * leafletAngle, length: size, width: size * leafletWidth,
                      droop: leafletDroop, widest: 0.35, baseWidth: size * 0.2, steps: 6)
            }
        }
    }

    /// A rounded clump of foliage: overlapping discs along an ellipse.
    private static func clump(_ path: CGMutablePath, centre c: CGPoint, rx: Double, ry: Double, rng: inout SeededRandom, lumps: Int = 9) {
        ellipse(path, CGRect(x: c.x - rx * 0.8, y: c.y - ry * 0.75, width: rx * 1.6, height: ry * 1.5))
        for i in 0..<lumps {
            let a = Double(i) / Double(lumps) * 2 * .pi + rng.next() * 0.4
            let r = min(rx, ry) * (0.38 + 0.22 * rng.next())
            let q = CGPoint(x: c.x + cos(a) * (rx - r * 0.9), y: c.y + sin(a) * (ry - r * 0.9) * (sin(a) > 0 ? 0.7 : 1))
            ellipse(path, CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
        }
    }

    // MARK: - Plants

    /// Tī kōuka: a bare trunk that forks into a few branches, each crowned with a burst of
    /// long strap leaves, the old leaves hanging in a skirt below.
    private static func cabbageTree(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        let lean = (rng.next() - 0.5) * 0.12
        let base = CGPoint(x: 0, y: 0)
        let fork = CGPoint(x: sin(lean) * h * 0.5, y: -h * (0.5 + rng.next() * 0.08))
        limb(d.dark, from: base, to: fork, w0: h * 0.06, w1: h * 0.04, bow: 0.03 * (rng.next() - 0.5))
        // A sliver of light down the trunk's lit side.
        limb(d.lit, from: CGPoint(x: base.x + side * h * 0.018, y: base.y - h * 0.02),
             to: CGPoint(x: fork.x + side * h * 0.012, y: fork.y + h * 0.04), w0: h * 0.012, w1: h * 0.007, bow: 0)
        var heads: [(CGPoint, Double)] = []
        let count = 2 + Int(rng.next() * 2.4)
        for i in 0..<count {
            let spreadAngle = (Double(i) / Double(max(count - 1, 1)) - 0.5) * 1.1 + (rng.next() - 0.5) * 0.2
            let len = h * (0.24 + rng.next() * 0.16) * (i == count / 2 ? 1.15 : 1)
            let tip = CGPoint(x: fork.x + sin(spreadAngle) * len, y: fork.y - cos(spreadAngle) * len)
            limb(d.dark, from: fork, to: tip, w0: h * 0.032, w1: h * 0.022, bow: (rng.next() - 0.5) * 0.12)
            heads.append((tip, 0.9 + rng.next() * 0.25))
            // A second fork on one branch.
            if i == 0 && count < 4 {
                let a2 = spreadAngle - 0.45
                let t2 = CGPoint(x: tip.x + sin(a2) * h * 0.13, y: tip.y - cos(a2) * h * 0.13)
                limb(d.dark, from: CGPoint(x: (fork.x + tip.x) / 2, y: (fork.y + tip.y) / 2), to: t2, w0: h * 0.022, w1: h * 0.017, bow: 0.05)
                heads.append((t2, 0.75))
            }
        }
        for (c, scale) in heads {
            let L = h * 0.19 * scale
            // Skirt: dead leaves hanging straight down.
            for k in 0..<9 {
                let a = .pi + (Double(k) / 8 - 0.5) * 0.7 + (rng.next() - 0.5) * 0.08
                blade(d.dark, from: CGPoint(x: c.x, y: c.y + L * 0.05), angle: a, length: L * (0.55 + rng.next() * 0.2),
                      width: L * 0.07, droop: 0, widest: 0.25, steps: 8)
            }
            // The live burst: leaves all round, upper ones stiff, side ones arching.
            let n = 30
            for k in 0..<n {
                let a = (Double(k) / Double(n) - 0.5) * 2 * 2.05 + (rng.next() - 0.5) * 0.12
                let sideways = abs(sin(a))
                let length = L * (0.85 + rng.next() * 0.3) * (1 - 0.15 * max(0, -cos(a)))
                let droop = 0.12 + sideways * 0.45 + max(0, -cos(a)) * 0.2
                let path = (sin(a) * side > 0.15 && rng.next() > 0.35) || (cos(a) > 0.85 && rng.next() > 0.6) ? d.lit : d.dark
                blade(path, from: c, angle: a, length: length, width: L * 0.07, droop: droop, widest: 0.3, steps: 12)
            }
        }
    }

    /// Ponga, the silver fern: a stout trunk with a crown of long arching fronds.
    private static func ponga(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        let top = CGPoint(x: (rng.next() - 0.5) * h * 0.08, y: -h * 0.62)
        limb(d.dark, from: .zero, to: top, w0: h * 0.085, w1: h * 0.06, bow: (rng.next() - 0.5) * 0.06)
        // Old frond bases give the trunk a ragged edge.
        for k in 0..<7 {
            let t = 0.35 + Double(k) * 0.09
            let c = CGPoint(x: top.x * t, y: top.y * t)
            let s: Double = k % 2 == 0 ? 1 : -1
            blade(d.dark, from: c, angle: .pi * 0.5 * s + 0.4 * s, length: h * 0.05, width: h * 0.02, droop: 0.9, steps: 6)
        }
        // Dead fronds hanging down the trunk.
        for s in [-1.0, 1.0] {
            frond(d.dark, from: top, angle: s * 2.5, length: h * 0.32, droop: 0.1, leaflet: h * 0.035, pairs: 14,
                  leafletAngle: 0.6, leafletDroop: 0.3)
        }
        // Fronds spread like an umbrella: out and arching down, none standing straight up.
        let n = 10
        for k in 0..<n {
            let u = Double(k) / Double(n - 1) - 0.5
            let a = (u < 0 ? -1.0 : 1.0) * (0.55 + abs(u) * 2 * 1.05) + (rng.next() - 0.5) * 0.12
            let length = h * (0.52 + rng.next() * 0.1)
            let droop = 0.5 + abs(sin(a)) * 0.45
            let lit = sin(a) * side > 0.3 && rng.next() > 0.35
            frond(lit ? d.lit : d.dark, from: top, angle: a, length: length, droop: droop, leaflet: h * 0.075, pairs: 24,
                  leafletAngle: 0.95, leafletDroop: 0.2, leafletWidth: 0.26)
        }
        // A young frond still rising, and the koru.
        frond(d.dark, from: top, angle: (rng.next() - 0.5) * 0.4, length: h * 0.3, droop: 0.15, leaflet: h * 0.05, pairs: 16,
              leafletAngle: 0.9, leafletDroop: 0.1, leafletWidth: 0.26)
    }

    /// Ground ferns: a few fronds arching out of the corner.
    private static func groundFern(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        let n = 5
        for k in 0..<n {
            let u = Double(k) / Double(n - 1) - 0.5
            let a = u * 2.0 + (rng.next() - 0.5) * 0.15
            let length = h * (1.0 + rng.next() * 0.25) * (1 - 0.25 * abs(u))
            let lit = u * side > 0.1
            frond(lit ? d.lit : d.dark, from: CGPoint(x: u * h * 0.12, y: 0), angle: a, length: length,
                  droop: 0.35 + abs(u) * 0.9, leaflet: h * 0.09, pairs: 26, leafletAngle: 0.95, leafletDroop: 0.15, leafletWidth: 0.28)
        }
    }

    /// Harakeke: a fan of stiff sword leaves, some folded over at the tip, and tall flower
    /// stalks above them.
    private static func flax(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        // Flower stalks first, behind the leaves.
        let stalks = 2 + Int(rng.next() * 2)
        for k in 0..<stalks {
            let x = (Double(k) - Double(stalks - 1) / 2) * h * 0.12 + (rng.next() - 0.5) * h * 0.05
            let a = (rng.next() - 0.5) * 0.16 + x / h * 0.5
            let L = h * (0.95 + rng.next() * 0.2)
            let start = CGPoint(x: x * 0.4, y: 0)
            blade(d.dark, from: start, angle: a, length: L, width: h * 0.016, droop: 0, widest: 0.02, baseWidth: h * 0.018, steps: 10)
            // Side shoots up the top half, each holding a few flowers.
            for j in 0..<7 {
                let t = 0.5 + Double(j) * 0.07
                let c = bent(start, angle: a, length: L, droop: 0, t: t)
                let s: Double = j % 2 == 0 ? 1 : -1
                let sa = a + s * 0.75
                let len = h * 0.07 * (1.1 - Double(j) * 0.07)
                limb(d.dark, from: c, to: CGPoint(x: c.x + sin(sa) * len, y: c.y - cos(sa) * len), w0: h * 0.008, w1: h * 0.005, bow: -0.15 * s)
                let tip = CGPoint(x: c.x + sin(sa) * len, y: c.y - cos(sa) * len)
                for f in 0..<3 {
                    let fa = sa + (Double(f) - 1) * 0.5
                    blade(d.flowers, from: tip, angle: fa, length: h * 0.038, width: h * 0.014, droop: 0.2, widest: 0.6, steps: 6)
                }
            }
        }
        let n = 15
        for k in 0..<n {
            let u = Double(k) / Double(n - 1) - 0.5
            let a = u * 1.7 + (rng.next() - 0.5) * 0.1
            let length = h * (0.5 + (1 - abs(u) * 1.4) * 0.28 + rng.next() * 0.08)
            let bentOver = abs(u) > 0.25 && rng.next() > 0.45
            let droop = bentOver ? 0.5 + rng.next() * 0.3 : 0.06 + abs(u) * 0.25
            let lit = u * side > 0.05 && rng.next() > 0.35
            blade(lit ? d.lit : d.dark, from: CGPoint(x: u * h * 0.1, y: 0), angle: a, length: length, width: h * 0.05,
                  droop: droop, widest: 0.25, baseWidth: h * 0.035, steps: 14)
        }
    }

    /// Tussock: a fountain of fine blades.
    private static func tussock(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        let n = 70
        for k in 0..<n {
            let u = rng.next() - 0.5
            let a = u * 2.6
            let length = h * (0.7 + rng.next() * 0.35) * (1 - 0.25 * abs(u))
            let droop = 0.2 + abs(u) * 0.9
            let lit = u * side > -0.05 && rng.next() > 0.45
            blade(lit ? d.lit : d.dark, from: CGPoint(x: u * h * 0.3, y: 0), angle: a, length: length, width: h * 0.022,
                  droop: droop, widest: 0.12, baseWidth: h * 0.02, steps: 12)
            _ = k
        }
        ellipse(d.dark, CGRect(x: -h * 0.22, y: -h * 0.1, width: h * 0.44, height: h * 0.2))
    }

    /// Pōhutukawa: a low, wide coastal tree on gnarled limbs, crimson with flowers.
    private static func pohutukawa(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        let lean = -side * 0.35
        let crown = CGPoint(x: sin(lean) * h * 0.4, y: -h * 0.42)
        limb(d.dark, from: CGPoint(x: -h * 0.05, y: 0), to: crown, w0: h * 0.12, w1: h * 0.06, bow: 0.12)
        limb(d.dark, from: CGPoint(x: h * 0.05, y: 0), to: CGPoint(x: crown.x + side * h * 0.3, y: crown.y + h * 0.05), w0: h * 0.09, w1: h * 0.04, bow: -0.15)
        limb(d.dark, from: CGPoint(x: crown.x * 0.5, y: -h * 0.2), to: CGPoint(x: crown.x - side * h * 0.35, y: crown.y + h * 0.02), w0: h * 0.06, w1: h * 0.03, bow: 0.2)
        limb(d.dark, from: CGPoint(x: crown.x * 0.7, y: -h * 0.3), to: CGPoint(x: crown.x - side * h * 0.05, y: -h * 0.75), w0: h * 0.05, w1: h * 0.025, bow: -0.1)
        limb(d.dark, from: CGPoint(x: crown.x * 0.8, y: -h * 0.36), to: CGPoint(x: crown.x + side * h * 0.2, y: -h * 0.7), w0: h * 0.04, w1: h * 0.02, bow: 0.1)
        // A wide dome of clumps.
        let centres: [(Double, Double, Double)] = [(-0.45, 0.55, 0.22), (-0.15, 0.72, 0.26), (0.18, 0.78, 0.27), (0.48, 0.62, 0.23),
                                                    (0.68, 0.48, 0.17), (-0.66, 0.42, 0.16), (0.02, 0.92, 0.2), (0.3, 0.95, 0.16), (-0.3, 0.9, 0.17),
                                                    (0.0, 0.6, 0.2)]
        var tops: [CGPoint] = []
        for (x, y, r) in centres {
            let c = CGPoint(x: crown.x + x * h * 0.62, y: -h * y)
            clump(d.dark, centre: c, rx: h * r * 0.95, ry: h * r * 0.62, rng: &rng)
            tops.append(c)
        }
        // Flowers: small crimson dabs over the upper, lit side of each clump.
        for c in tops {
            for _ in 0..<16 {
                let a = -.pi / 2 + (rng.next() - 0.5) * 2.2 + side * 0.3
                let r = h * 0.11 * sqrt(rng.next())
                let q = CGPoint(x: c.x + cos(a) * r * 1.4, y: c.y + sin(a) * r * 0.85 - h * 0.03)
                let s = h * (0.012 + rng.next() * 0.012)
                ellipse(d.flowers, CGRect(x: q.x - s, y: q.y - s * 0.8, width: 2 * s, height: 1.6 * s))
            }
        }
    }

    /// Nīkau: a slim ringed trunk, a smooth crown shaft, and a shuttlecock of feathered fronds.
    private static func nikau(_ d: inout Drawing, h: Double, side: Double, rng: inout SeededRandom) {
        let bow = (rng.next() - 0.5) * 0.08
        let shaftBase = CGPoint(x: bow * h * 0.6, y: -h * 0.66)
        limb(d.dark, from: .zero, to: shaftBase, w0: h * 0.045, w1: h * 0.038, bow: bow)
        // Rings on the trunk, in the lit tone.
        for k in 1..<12 {
            let t = Double(k) / 12
            let c = CGPoint(x: shaftBase.x * t + sin(t * .pi) * bow * h * 0.66 * -1, y: shaftBase.y * t)
            ellipse(d.lit, CGRect(x: c.x - h * 0.019, y: c.y - h * 0.0025, width: h * 0.038, height: h * 0.005))
        }
        // The crown shaft: a smooth swelling.
        let shaftTop = CGPoint(x: shaftBase.x, y: shaftBase.y - h * 0.11)
        blade(d.dark, from: shaftBase, angle: 0, length: h * 0.13, width: h * 0.07, droop: 0, widest: 0.45, baseWidth: h * 0.045, steps: 10)
        blade(d.lit, from: CGPoint(x: shaftBase.x + side * h * 0.014, y: shaftBase.y - h * 0.01), angle: 0, length: h * 0.1,
              width: h * 0.018, droop: 0, widest: 0.45, steps: 8)
        let n = 8
        for k in 0..<n {
            let a = (Double(k) / Double(n - 1) - 0.5) * 1.9 + (rng.next() - 0.5) * 0.1
            let length = h * (0.34 + rng.next() * 0.06)
            let droop = 0.1 + abs(sin(a)) * 0.6
            let lit = sin(a) * side > 0.3
            let path = lit ? d.lit : d.dark
            blade(path, from: shaftTop, angle: a, length: length, width: h * 0.014, droop: droop, widest: 0.05, steps: 12)
            // Long narrow leaflets hanging from both sides.
            for i in 0..<16 {
                let t = 0.12 + Double(i) / 16 * 0.86
                let c = bent(shaftTop, angle: a, length: length, droop: droop, t: t)
                let tg = tangent(angle: a, length: length, droop: droop, t: t)
                let along = atan2(tg.dx, -tg.dy)
                let size = h * 0.15 * (1 - 0.6 * t)
                for s in [-1.0, 1.0] {
                    blade(path, from: c, angle: along + s * 0.4, length: size, width: h * 0.011, droop: 0.9, widest: 0.3, steps: 8)
                }
            }
        }
    }
}

/// A small deterministic random sequence (SplitMix64), so the same subject always grows the
/// same plants.
nonisolated struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

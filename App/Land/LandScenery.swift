import CoreGraphics
import Foundation
import SallyCore

/// The poster's near layer: a plant or two framing the lower corners, and (above the
/// interface panel) a near hill with a pale road for Sally to drive in on. Drawn as vectors over
/// the land, so it stays sharp and moves with the pager for free.
nonisolated struct LandScenery: Hashable, Sendable, Codable {
    var left: LandFlora.Plant?
    var right: LandFlora.Plant?
    var seed: Int
    /// The light falls from the right of the view.
    var litRight: Bool
    var plantInk: UInt32
    var plantLit: UInt32
    var flowerInk: UInt32
    var hillInk: UInt32
    var hillLit: UInt32
    var roadInk: UInt32
    /// At dusk and night Sally's windows are lit and her headlights lay a wedge on the road.
    var vanLit: Bool = false
    var beamInk: UInt32 = 0

    /// Sally's picture: width over height, and where her wheels touch down, as a fraction of
    /// the picture's height from the top (from sprinter.svg).
    static let vanAspect: CGFloat = 204 / 96
    static let vanWheelLine: CGFloat = 92.5 / 96
    /// Her width as a fraction of the poster's.
    static let vanWidth: CGFloat = 0.21

    // MARK: - Choosing

    /// Plants for a place: by latitude, height, coast and region, varied by the seed. About a
    /// third of posters get none.
    static func choose(subject: Coordinate, field: LandField, view: PosterView, light: LandLight, inks: LandInks, seed: Int) -> LandScenery {
        let g = LandGrid.point(subject)
        let mpp = LandGrid.metresPerUnit(gridY: g.y)
        let altitude = field.isWater(g.x, g.y) ? 0 : Double(field.height(g))
        var coast = false
        for k in 0..<12 {
            let a = Double(k) / 12 * 2 * .pi
            for r in [1500.0, 3500] {
                let q = g + SIMD2(cos(a), sin(a)) * (r / mpp)
                if field.isWater(q.x, q.y), field.waterDistance(q) > 2 { coast = true }
            }
        }
        let region = LandRegion.of(subject)
        // The tall plant of the place, and its low companion.
        let tall: [LandFlora.Plant], low: [LandFlora.Plant]
        if altitude > 850 {
            tall = []; low = [.tussock]
        } else if region == .tawny {
            tall = [.cabbageTree]; low = [.tussock, .flax]
        } else if region == .west {
            tall = altitude > 350 || subject.lat < -44.3 ? [.ponga] : [.nikau, .ponga]; low = [.fern, .flax]
        } else if subject.lat > -38.6 && coast {
            tall = [.pohutukawa, .cabbageTree, .nikau]; low = [.flax, .fern]
        } else if coast {
            tall = [.cabbageTree, .ponga]; low = [.flax, .tussock]
        } else {
            tall = [.cabbageTree, .ponga]; low = [.flax, .fern]
        }
        var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 31 &+ 7))
        func any(_ a: [LandFlora.Plant]) -> LandFlora.Plant? { a.isEmpty ? nil : a[Int(rng.next() * Double(a.count)) % a.count] }
        // A third get nothing; the rest a tall plant on one side (sometimes with a low one
        // opposite), or only something low.
        var pick: (right: LandFlora.Plant?, left: LandFlora.Plant?) = (nil, nil)
        let roll = rng.next()
        let onRight = rng.next() < 0.55
        if roll < 0.32 {
            pick = (nil, nil)
        } else if roll < 0.62 || tall.isEmpty {
            let p = any(tall) ?? any(low)
            pick = onRight ? (p, nil) : (nil, p)
        } else if roll < 0.8 {
            let p = any(tall), q = any(low)
            pick = onRight ? (p, q) : (q, p)
        } else {
            let q = any(low)
            pick = onRight ? (q, nil) : (nil, q)
        }
        let sd = light.shadingDirection
        let sunSide = sin((LandGrid.bearing(of: SIMD2(sd.x, sd.y)) - view.bearing) * .pi / 180)
        let flower: UInt32 = switch light.mood {
        case .night: 0x5A2A3A
        case .dusk: 0xB8384A
        default: pick.right == .pohutukawa ? 0xC8352A : 0xC4472A
        }
        let lit = light.mood == .dusk || light.mood == .night
        return LandScenery(left: pick.left, right: pick.right, seed: seed, litRight: sunSide >= 0,
                           plantInk: inks.plant.hex, plantLit: inks.plantLit.hex, flowerInk: flower,
                           hillInk: inks.hill.hex, hillLit: inks.hillLit.hex, roadInk: inks.road.hex,
                           vanLit: lit, beamInk: inks.road.mixed(with: Ink(Self.lampInk), 0.55).hex)
    }

    // MARK: - Drawing

    /// The near layer laid out for a poster `size` points, in points from the top left.
    struct Layout {
        var hill: CGPath?
        var hillLit: CGPath?
        var road: CGPath?
        var plants = CGMutablePath()
        var plantsLit = CGMutablePath()
        var flowers = CGMutablePath()
        /// The road's centre line and half width, from left to right, for placing the van.
        var roadLine: [(point: CGPoint, halfWidth: CGFloat)] = []
    }

    /// `hill`: draw the near hill and its road (Today does, above its panel). `van`: leave the
    /// left corner clear for her.
    func layout(size: CGSize, horizon: CGFloat, floor: CGFloat, hill: Bool, van: Bool) -> Layout {
        var out = Layout()
        let W = size.width, H = size.height
        let floorY = floor * H
        let titleBottom = LandLight.titleZoneBottom(horizon: horizon) * H
        var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 131 &+ 3))
        let phase = rng.next() * 6.28

        if hill {
            func top(_ x: CGFloat) -> CGFloat {
                let u = x / W
                let rise = u < 0.25 ? 0 : (u > 1 ? 1 : pow((u - 0.25) / 0.75, 1.6))
                return floorY - H * (0.042 + 0.042 * rise + 0.006 * sin(u * 5.3 + phase))
            }
            let xs = stride(from: -0.15 * W, through: 1.15 * W, by: W / 60).map { $0 }
            let body = CGMutablePath()
            body.move(to: CGPoint(x: xs[0], y: max(floorY, H) + 4))
            for x in xs { body.addLine(to: CGPoint(x: x, y: top(x))) }
            body.addLine(to: CGPoint(x: xs.last!, y: max(floorY, H) + 4))
            body.closeSubpath()
            out.hill = body
            // A lit rim along the crest on the sunward half.
            let rim = CGMutablePath()
            let rimXs = xs.filter { litRight ? $0 > W * 0.45 : $0 < W * 0.55 }
            if let first = rimXs.first {
                rim.move(to: CGPoint(x: first, y: top(first)))
                for x in rimXs { rim.addLine(to: CGPoint(x: x, y: top(x))) }
                for x in rimXs.reversed() {
                    let fade = litRight ? min((x - W * 0.45) / (W * 0.2), 1) : min((W * 0.55 - x) / (W * 0.2), 1)
                    rim.addLine(to: CGPoint(x: x, y: top(x) + H * 0.005 * max(fade, 0)))
                }
                rim.closeSubpath()
                out.hillLit = rim
            }
            // The road: in from the left edge, climbing along the hill and running off the right
            // edge, narrowing with distance but never to a point.
            let x0 = -0.15 * W, x1 = 1.15 * W
            var upper: [CGPoint] = [], lower: [CGPoint] = []
            for i in 0...60 {
                let s = CGFloat(i) / 60
                let x = x0 + (x1 - x0) * s
                let y = top(x) + H * (0.011 + 0.022 * pow(1 - s, 1.4))
                let hw = H * (0.0045 + 0.0075 * pow(1 - s, 1.2))
                upper.append(CGPoint(x: x, y: y - hw))
                lower.append(CGPoint(x: x, y: y + hw))
                out.roadLine.append((CGPoint(x: x, y: y), hw))
            }
            let road = CGMutablePath()
            road.move(to: upper[0])
            for q in upper.dropFirst() { road.addLine(to: q) }
            for q in lower.reversed() { road.addLine(to: q) }
            road.closeSubpath()
            out.road = road
        }

        // Plants stand on the floor: with Today's panel their base is its top edge, so the
        // whole plant shows above it.
        // Below Today's panel top the feet are hidden, also at its rounded corners.
        let ground = floorY + (floor < 1 ? H * 0.035 : H * 0.01)
        // With Sally parked on the left, a left plant moves right.
        var right = self.right, left = self.left
        if van, let l = left {
            if right == nil { right = l }
            left = nil
        }
        let scale = 0.62 + 0.38 * rng.next()
        if let p = right {
            var x = W * (0.86 + 0.1 * rng.next())
            var h = p.isTall ? (ground - H * (0.2 + 0.1 * rng.next())) * (floor < 1 ? 1 : 0.55) * scale : H * (0.12 + 0.07 * rng.next())
            h = min(h, W * 0.85 / p.spread, ground - H * 0.1)
            var d = LandFlora.draw(p, height: Double(h), litRight: litRight, seed: seed)
            // Keep the title's text area clear: past its right edge, or under it.
            for _ in 0..<12 {
                let box = d.dark.boundingBox.offsetBy(dx: x, dy: ground)
                if box.minY >= titleBottom + H * 0.015 || box.minX >= W * PosterComposer.titleFreeX { break }
                if x < W * 0.97 { x += W * 0.025 } else { h *= 0.9; d = LandFlora.draw(p, height: Double(h), litRight: litRight, seed: seed) }
            }
            add(d, at: CGPoint(x: x, y: ground), to: &out)
            root(p, at: x, ground: ground, height: h, to: &out)
        }
        if let p = left {
            let x = W * (0.04 + 0.08 * rng.next())
            var h = p.isTall ? (ground - titleBottom - H * 0.05) * scale : H * (0.12 + 0.07 * rng.next())
            h = min(h, W * 0.9 / p.spread)
            var d = LandFlora.draw(p, height: Double(h), litRight: litRight, seed: seed &+ 1)
            for _ in 0..<12 {
                let box = d.dark.boundingBox.offsetBy(dx: x, dy: ground)
                if box.minY >= titleBottom + H * 0.03 { break }
                h *= 0.9
                d = LandFlora.draw(p, height: Double(h), litRight: litRight, seed: seed &+ 1)
            }
            add(d, at: CGPoint(x: x, y: ground), to: &out)
            root(p, at: x, ground: ground, height: h, to: &out)
        }
        return out
    }

    /// A tall plant's foot is never a bare stub: a low tuft of flax or tussock grows round it.
    private func root(_ p: LandFlora.Plant, at x: CGFloat, ground: CGFloat, height h: CGFloat, to out: inout Layout) {
        guard p.isTall else { return }
        let tuft: LandFlora.Plant = p == .cabbageTree && seed % 2 == 0 ? .tussock : .flax
        let d = LandFlora.draw(tuft, height: Double(max(h * 0.13, 14)), litRight: litRight, seed: seed &+ 5)
        add(LandFlora.Drawing(dark: d.dark, lit: d.lit, flowers: CGMutablePath()), at: CGPoint(x: x, y: ground - h * 0.02), to: &out)
    }

    private func add(_ d: LandFlora.Drawing, at p: CGPoint, to out: inout Layout) {
        let t = CGAffineTransform(translationX: p.x, y: p.y)
        out.plants.addPath(d.dark, transform: t)
        out.plantsLit.addPath(d.lit, transform: t)
        out.flowers.addPath(d.flowers, transform: t)
    }

    /// Where Sally is for `progress` (0 coming in at the left edge, 1 parked): the centre of
    /// her wheel line and the road's slope there, in points.
    static func vanPlacement(progress: CGFloat, layout: Layout, size: CGSize) -> (point: CGPoint, angle: CGFloat)? {
        guard layout.roadLine.count > 2 else { return nil }
        let w = size.width * vanWidth
        let x = -w * 0.7 + (size.width * 0.22 + w * 0.7) * min(max(progress, 0), 1)
        let line = layout.roadLine
        var i = 0
        while i < line.count - 2 && line[i + 1].point.x < x { i += 1 }
        let a = line[i], b = line[i + 1]
        let t = (x - a.point.x) / max(b.point.x - a.point.x, 1e-6)
        let y = a.point.y + (b.point.y - a.point.y) * t + a.halfWidth * 0.25
        let angle = atan2(b.point.y - a.point.y, b.point.x - a.point.x)
        return (CGPoint(x: x, y: y), angle)
    }

    /// Lamp light: the design system's sunlight ink.
    static let lampInk: UInt32 = 0xF7C873

    /// Sally's lit windows and her headlight wedge, in her own frame: the origin at the middle
    /// of her wheel line, y down, for a picture `w` wide. From sprinter.svg (viewBox 0 -4 204 96).
    static func vanLights(width w: CGFloat) -> (windows: CGPath, beam: CGPath) {
        let h = w / vanAspect
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x / 204 * w - w / 2, y: (y + 4) / 96 * h - h * vanWheelLine) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat) -> CGRect {
            let a = p(x, y), b = p(x + rw, y + rh)
            return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
        }
        let windows = CGMutablePath()
        let r = 3.5 / 204 * w
        windows.addRoundedRect(in: rect(24, 15, 36, 18), cornerWidth: r, cornerHeight: r)
        windows.addRoundedRect(in: rect(92, 15, 36, 18), cornerWidth: r, cornerHeight: r)
        windows.move(to: p(139, 16))
        windows.addQuadCurve(to: p(150, 21), control: p(146, 16))
        windows.addLine(to: p(160.5, 37))
        windows.addQuadCurve(to: p(158, 39), control: p(161, 39))
        windows.addLine(to: p(139, 39))
        windows.closeSubpath()
        // The beam: from the lamp, spreading forward and down onto the road ahead of her.
        let beam = CGMutablePath()
        beam.move(to: p(193, 49))
        beam.addLine(to: p(345, 68))
        beam.addLine(to: p(335, 94))
        beam.addLine(to: p(193, 56))
        beam.closeSubpath()
        return (windows, beam)
    }

    /// Draws the near layer into a context whose origin is the top left (y down).
    func draw(in ctx: CGContext, size: CGSize, horizon: CGFloat, floor: CGFloat, hill: Bool, van: CGFloat?, vanImage: CGImage?) {
        let l = layout(size: size, horizon: horizon, floor: floor, hill: hill, van: van != nil)
        func fill(_ p: CGPath?, _ hex: UInt32) {
            guard let p else { return }
            ctx.addPath(p)
            ctx.setFillColor(Ink(hex).cgColor)
            ctx.fillPath()
        }
        fill(l.hill, hillInk)
        fill(l.hillLit, hillLit)
        fill(l.road, roadInk)
        if let van, let vanImage, let place = Self.vanPlacement(progress: van, layout: l, size: size) {
            let w = size.width * Self.vanWidth, h = w / Self.vanAspect
            ctx.saveGState()
            ctx.translateBy(x: place.point.x, y: place.point.y)
            ctx.rotate(by: place.angle)
            let lights = vanLit ? Self.vanLights(width: w) : nil
            if let lights {
                ctx.addPath(lights.beam)
                ctx.setFillColor(Ink(beamInk).cgColor)
                ctx.fillPath()
            }
            // The image draws upright in a flipped context.
            ctx.translateBy(x: 0, y: -h * Self.vanWheelLine + h)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(vanImage, in: CGRect(x: -w / 2, y: 0, width: w, height: h))
            ctx.restoreGState()
            if let lights {
                ctx.saveGState()
                ctx.translateBy(x: place.point.x, y: place.point.y)
                ctx.rotate(by: place.angle)
                ctx.addPath(lights.windows)
                ctx.setFillColor(Ink(Self.lampInk).cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }
        fill(l.plants, plantInk)
        fill(l.plantsLit, plantLit)
        fill(l.flowers, flowerInk)
    }
}

nonisolated extension Ink {
    var hex: UInt32 {
        UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
    }
}

import CoreGraphics
import Foundation
import Metal
import SallyCore
import simd

/// A poster's art in layers: the banded sky, the disc (sun or moon), and the land with its
/// sky cut out. Layers let the poster move them separately (pager parallax, the light coming
/// up) without drawing again.
nonisolated struct LandArt: @unchecked Sendable {
    let sky: CGImage
    let land: CGImage
    /// How near each pixel of the land is, the same size as `land`: grey 255 for the nearest
    /// land in frame, falling toward 0 with distance and 0 for the sky (see `LandDepth`). Lets
    /// the tilt parallax move every pixel by its own distance. Nil when it could not be drawn.
    var depth: CGImage? = nil
    /// The disc's centre as fractions of the width and height from the top left, and its radius
    /// as a fraction of the width. Nil when it is out of frame or below the horizon.
    let disc: Disc?
    /// The flat ink the art ends in at the bottom edge.
    let foregroundInk: Ink
    let view: PosterView
    let size: CGSize   // pixels
    /// The near layer (plants, and the hill and road when asked for), drawn as vectors.
    var scenery: LandScenery? = nil
    var horizon: CGFloat = 0.5

    struct Disc: Hashable, Sendable {
        let center: CGPoint
        let radius: CGFloat
        let ink: Ink
        /// For the moon: the lit fraction and which side is lit; nil for the sun.
        let illumination: Double?
        let waxing: Bool
        /// For a moon that is not full: the unlit part, one step lighter than the sky behind it,
        /// so the whole round disc always reads.
        var shadow: Ink? = nil
    }

    /// All layers flattened into one image, with the near layer: `floor` and `van` as on
    /// `LandPoster`.
    func flattened(floor: CGFloat = 1, van: CGFloat? = nil, vanImage: CGImage? = nil) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(sky, in: rect)
        if let disc {
            ctx.saveGState()
            // CoreGraphics' origin is the bottom left.
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            if let shadow = disc.shadow {
                ctx.addPath(LandArt.discCircle(disc, in: CGSize(width: w, height: h)))
                ctx.setFillColor(shadow.cgColor)
                ctx.fillPath()
            }
            ctx.addPath(LandArt.discPath(disc, in: CGSize(width: w, height: h)))
            ctx.setFillColor(disc.ink.cgColor)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
        }
        ctx.draw(land, in: rect)
        if let scenery {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            scenery.draw(in: ctx, size: CGSize(width: w, height: h), horizon: horizon, floor: floor,
                         hill: floor < 1 || van != nil, van: van, vanImage: vanImage)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// The disc's shape in a frame of `size` with the origin at the top left: a circle for the
    /// sun, the lit part for the moon.
    /// The whole round disc.
    static func discCircle(_ disc: Disc, in size: CGSize) -> CGPath {
        let r = disc.radius * size.width
        let c = CGPoint(x: disc.center.x * size.width, y: disc.center.y * size.height)
        return CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
    }

    static func discPath(_ disc: Disc, in size: CGSize) -> CGPath {
        let r = disc.radius * size.width
        let c = CGPoint(x: disc.center.x * size.width, y: disc.center.y * size.height)
        let circle = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        guard let lit = disc.illumination, lit < 0.97 else { return CGPath(ellipseIn: circle, transform: nil) }
        // The lit limb is a half circle; the terminator a half ellipse of half width
        // |1 - 2 lit| r. In the southern hemisphere a waxing moon is lit on the left.
        let path = CGMutablePath()
        let side: CGFloat = disc.waxing ? -1 : 1
        let k = CGFloat(1 - 2 * lit)
        let steps = 64
        for i in 0...steps {
            let phi = -CGFloat.pi / 2 + CGFloat.pi * CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: c.x + side * r * cos(phi), y: c.y + r * sin(phi))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        for i in 0...steps {
            let phi = CGFloat.pi / 2 - CGFloat.pi * CGFloat(i) / CGFloat(steps)
            path.addLine(to: CGPoint(x: c.x + side * k * r * cos(phi), y: c.y + r * sin(phi)))
        }
        path.closeSubpath()
        return path
    }
}

/// Draws poster art with the land shader, off screen.
nonisolated struct LandPainter: Sendable {
    let engine: LandEngine

    /// Supersampling of the land layer per axis. Two gives clean edges at phone resolutions.
    static let supersample = 2

    struct Options: Sendable {
        var horizon: Double
        /// Pixels per point, for stars and other sizes kept constant on screen.
        var pointScale: Double
        /// 0...1, from the subject: wobbles, clouds.
        var seed: Double
        /// From the subject: picks the palette and the sky's shape.
        var variant: Int = 0
        var region: LandRegion = .temperate
        /// The place, for choosing its plants; nil draws no near layer.
        var subject: Coordinate? = nil
    }

    /// The disc's radius as a fraction of the poster width.
    static func discRadius(light: LandLight) -> Double {
        switch (light.mood, light.disc?.kind) {
        case (.night, _), (_, .moon?): 0.085
        case (.day, _): 0.12
        default: 0.168
        }
    }

    func paint(view: PosterView, light: LandLight, width: Int, height: Int, options: Options) -> LandArt? {
        var stats = PosterStats("")
        return paint(view: view, light: light, width: width, height: height, options: options, stats: &stats)
    }

    func paint(view: PosterView, light: LandLight, width: Int, height: Int, options: Options, stats: inout PosterStats) -> LandArt? {
        let inks = light.inks(seed: options.variant, region: options.region)
        let cam = view.camera()
        let aspect = Double(width) / Double(height)
        let discPoint = light.disc.flatMap { view.skyPoint(azimuth: $0.azimuth, altitude: $0.altitude, aspect: aspect) }
        var u = PosterUniforms()
        u.eye = SIMD4(Float(cam.eye.x), Float(cam.eye.y), Float(cam.eye.z), Float(view.metresPerUnit))
        u.forward = SIMD4(SIMD3<Float>(cam.forward), 0)
        u.right = SIMD4(SIMD3<Float>(cam.right), 0)
        u.up = SIMD4(SIMD3<Float>(cam.up), 0)
        let sd = light.shadingDirection
        let strength: Float = switch light.mood { case .golden, .dusk: 1; case .dawn: 0.8; case .day: 0.45; case .night: 0.5 }
        u.sun = SIMD4(SIMD3<Float>(sd), strength)
        u.misc = SIMD4(1, Float(view.exaggeration), engine.heightScale, Float(options.seed))
        u.sky = SIMD4(Float(options.horizon), LandInks.skyWobble, light.mood == .night ? 1 : 0, Float(options.pointScale))
        u.bands = SIMD4(LandInks.skyBandEdges, 0)
        u.skyInk = (inks.sky[0].simd, inks.sky[1].simd, inks.sky[2].simd, inks.sky[3].simd)
        u.waterInk = inks.water.simd
        u.waterLit = inks.waterLit.simd
        u.snowLit = inks.snowLit.simd
        u.snowShade = inks.snowShade.simd
        u.mist = inks.mist.simd
        u.starInk = inks.star.simd
        u.lit = (inks.lit[0].simd, inks.lit[1].simd, inks.lit[2].simd, inks.lit[3].simd)
        u.shade = (inks.shade[0].simd, inks.shade[1].simd, inks.shade[2].simd, inks.shade[3].simd)
        u.mistSteps = inks.mistSteps
        // Distance steps stretch with the view: a far eye pushes the first step out.
        if view.mistKm.count == 4 {
            u.mistRanges = SIMD4(view.mistKm.map(Float.init))
        } else {
            let base = max(8, view.eyeMetres / 1000 * 4)
            u.mistRanges = SIMD4(Float(base), Float(base * 2.4), Float(base * 4.6), Float(base * 8.2))
        }
        u.cloudInk = inks.cloud.simd
        // The sky's shape: long wavy bands, broad arcs about the sun, or flat stacked clouds.
        let style = (options.variant / 4 + Int(options.seed * 997)) % 3
        var arcX = 0.3 + 0.4 * options.seed
        if let p = discPoint, p.x > 0.05, p.x < 0.95 { arcX = p.x }
        let titleBottom = Double(LandLight.titleZoneBottom(horizon: CGFloat(options.horizon)))
        // Stars and clouds stay out of the title zone. A tall sky (a place's detail, horizon
        // near 0.7) carries a name of two lines and a distance line under it: keep further clear.
        let clearTop = titleBottom + (options.horizon > 0.6 ? 0.09 : 0.02)
        u.skyShape = SIMD4(Float(style), Float(arcX), Float(clearTop), Float(options.horizon - 0.06))
        if style == 2 {
            let radius = Self.discRadius(light: light)
            var c = PosterClouds.layout(width: Double(width), height: Double(height), pointScale: options.pointScale,
                                        top: clearTop + 0.015, bottom: options.horizon - 0.05,
                                        seed: UInt64(options.variant &* 1000 &+ Int(options.seed * 1000)) &+ 77,
                                        disc: discPoint.map { (CGPoint(x: $0.x, y: $0.y), radius) })
            while c.count < 4 { c.append(.zero) }
            u.clouds = (c[0], c[1], c[2], c[3])
        }

        let tanV = tan(view.verticalFOV * .pi / 360)
        guard let sky = render(u, layer: 1, width: width, height: height, supersample: 1, tanV: tanV, zScale: cam.zScale) else { return nil }
        stats.lap("sky")
        guard let land = render(u, layer: 2, width: width, height: height, supersample: Self.supersample, tanV: tanV, zScale: cam.zScale)
        else { return nil }
        stats.lap("land")
        let depth = renderDepth(u, width: width, height: height, tanV: tanV, zScale: cam.zScale, stats: &stats)

        var disc: LandArt.Disc?
        if let d = light.disc, let p = discPoint {
            let radius = Self.discRadius(light: light)
            let illumination: Double?, waxing: Bool
            if case .moon(let i, let w) = d.kind { illumination = i; waxing = w } else { illumination = nil; waxing = false }
            // Never behind the title's text: left of the free edge, the disc stays under the title zone.
            let titleBottom = Double(LandLight.titleZoneBottom(horizon: CGFloat(options.horizon)))
            let clearOfTitle = p.y - radius * aspect > titleBottom || p.x - radius > PosterComposer.titleFreeX
            // The moon is never cut by the frame's edge.
            let inside = illumination == nil || (p.x - radius > 0.02 && p.x + radius < 0.98 && p.y - radius * aspect > 0.01)
            if clearOfTitle, inside, p.x > -radius, p.x < 1 + radius, p.y > -radius * aspect, p.y < options.horizon + 0.05 {
                var shadow: Ink?
                if let lit = illumination, lit < 0.97 {
                    let x = min(max(Int(p.x * Double(width)), 0), width - 1), y = min(max(Int(p.y * Double(height)), 0), height - 1)
                    let i = (y * width + x) * 4
                    let behind = Ink(UInt32(sky.pixels[i]) << 16 | UInt32(sky.pixels[i + 1]) << 8 | UInt32(sky.pixels[i + 2]))
                    shadow = behind.mixed(with: inks.disc, 0.14)
                }
                disc = LandArt.Disc(center: CGPoint(x: p.x, y: p.y), radius: radius, ink: inks.disc,
                                    illumination: illumination, waxing: waxing, shadow: shadow)
            }
        }
        let foreground = Self.dominantBottomInk(land.pixels, width: width, height: height) ?? inks.foreground
        stats.lap("disc")
        let scenery = options.subject.map {
            LandScenery.choose(subject: $0, field: engine.field, view: view, light: light, inks: inks, seed: options.variant &* 1000 &+ Int(options.seed * 1000))
        }
        stats.lap("scenery")
        return LandArt(sky: sky.image, land: land.image, depth: depth, disc: disc, foregroundInk: foreground, view: view,
                       size: CGSize(width: width, height: height), scenery: scenery, horizon: CGFloat(options.horizon))
    }

    /// The depth layer: the shader's inverse distance per pixel, made into nearness (see
    /// `LandDepth.nearness`). One sample per pixel: the parallax moves whole pixels.
    private func renderDepth(_ uniforms: PosterUniforms, width: Int, height: Int, tanV: Double, zScale: Double,
                             stats: inout PosterStats) -> CGImage? {
        var u = uniforms
        u.frame = SIMD4(Float(width), Float(height), Float(tanV), Float(zScale))
        u.misc.x = 3
        let device = engine.device
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let nd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        nd.usage = [.shaderWrite]
        nd.storageMode = .shared
        guard let target = device.makeTexture(descriptor: d), let near = device.makeTexture(descriptor: nd) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let pipeline = engine.depthPipeline, let nearness = engine.nearnessPipeline,
              let cb = engine.queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<PosterUniforms>.stride, index: 0)
        enc.setFragmentTexture(engine.heights, index: 0)
        enc.setFragmentTexture(engine.water, index: 1)
        enc.setFragmentTexture(engine.heightMax, index: 2)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else {
            LandEngine.log.error("poster depth failed: \(String(describing: cb.error), privacy: .public)")
            return nil
        }
        var inverse = [Float](repeating: 0, count: width * height)
        target.getBytes(&inverse, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard var reference = LandDepth.reference(inverseDistance: inverse, width: width, height: height),
              let cb2 = engine.queue.makeCommandBuffer(), let compute = cb2.makeComputeCommandEncoder() else { return nil }
        compute.setComputePipelineState(nearness)
        compute.setTexture(target, index: 0)
        compute.setTexture(near, index: 1)
        compute.setBytes(&reference, length: MemoryLayout<Float>.stride, index: 0)
        compute.dispatchThreadgroups(MTLSize(width: (width + 15) / 16, height: (height + 15) / 16, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        compute.endEncoding()
        cb2.commit()
        cb2.waitUntilCompleted()
        guard cb2.status == .completed else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        near.getBytes(&bytes, bytesPerRow: width, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        stats.lap("depth")
        return LandDepth.image(nearness: bytes, width: width, height: height)
    }

    private struct Rendered { let image: CGImage; let pixels: [UInt8] }

    private func render(_ uniforms: PosterUniforms, layer: Float, width: Int, height: Int, supersample: Int, tanV: Double, zScale: Double) -> Rendered? {
        var u = uniforms
        let rw = width * supersample, rh = height * supersample
        u.frame = SIMD4(Float(rw), Float(rh), Float(tanV), Float(zScale))
        u.misc.x = layer
        u.sky.w *= Float(supersample)
        let device = engine.device
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: rw, height: rh, mipmapped: supersample > 1)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        guard let target = device.makeTexture(descriptor: d) else { return nil }
        let rd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        rd.storageMode = .shared
        guard let readback = device.makeTexture(descriptor: rd) else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let cb = engine.queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        enc.setRenderPipelineState(engine.posterPipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<PosterUniforms>.stride, index: 0)
        enc.setFragmentTexture(engine.heights, index: 0)
        enc.setFragmentTexture(engine.water, index: 1)
        enc.setFragmentTexture(engine.heightMax, index: 2)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        guard let blit = cb.makeBlitCommandEncoder() else { return nil }
        if supersample > 1 {
            // Mip level 1 is the 2 x 2 box average: premultiplied, so edges against the sky stay clean.
            blit.generateMipmaps(for: target)
        }
        blit.copy(from: target, sourceSlice: 0, sourceLevel: supersample > 1 ? 1 : 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: readback, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else {
            LandEngine.log.error("poster render failed: \(String(describing: cb.error), privacy: .public)")
            return nil
        }
        var px = [UInt8](repeating: 0, count: width * height * 4)
        readback.getBytes(&px, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return Rendered(image: image, pixels: px)
    }

    /// The most common opaque colour along the bottom few rows.
    private static func dominantBottomInk(_ px: [UInt8], width: Int, height: Int) -> Ink? {
        var counts: [UInt32: Int] = [:]
        let rows = max(2, height / 60)
        for y in (height - rows)..<height {
            for x in stride(from: 0, to: width, by: 2) {
                let i = (y * width + x) * 4
                guard px[i + 3] == 255 else { continue }
                let key = UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2])
                counts[key, default: 0] += 1
            }
        }
        guard let top = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
        return Ink(top.key)
    }
}

/// Mirrors `PosterUniforms` in Land.msl.
nonisolated struct PosterUniforms {
    var eye = SIMD4<Float>(), forward = SIMD4<Float>(), right = SIMD4<Float>(), up = SIMD4<Float>()
    var sun = SIMD4<Float>(), frame = SIMD4<Float>(), misc = SIMD4<Float>(), sky = SIMD4<Float>(), bands = SIMD4<Float>()
    var skyInk = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var waterInk = SIMD4<Float>(), waterLit = SIMD4<Float>(), snowLit = SIMD4<Float>(), snowShade = SIMD4<Float>()
    var mist = SIMD4<Float>(), starInk = SIMD4<Float>()
    var lit = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var shade = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var mistSteps = SIMD4<Float>(), mistRanges = SIMD4<Float>()
    var cloudInk = SIMD4<Float>(), skyShape = SIMD4<Float>()
    var clouds = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
}

/// Where the clouds of a cloud sky go: two to four long flat clouds, each in its own row so
/// none overlap, staggered left and right, and clear of the sun or moon unless one passes
/// cleanly in front of its lower third. In pixels: x centre, y of the flat base, length, body
/// thickness. Matches `cloudShape` in Land.msl.
nonisolated enum PosterClouds {
    /// A cloud's full height (body plus the biggest hump) for a body thickness.
    static func height(_ th: Double) -> Double { th * 2.6 }

    static func layout(width W: Double, height H: Double, pointScale pt: Double, top: Double, bottom: Double,
                       seed: UInt64, disc: (center: CGPoint, radius: Double)?) -> [SIMD4<Float>] {
        var rng = SeededRandom(seed: seed)
        let bandTop = top * H, bandBottom = bottom * H
        var count = 2 + Int(rng.next() * 3)
        // Short bodies, thin against their humps: the length is about 13 body thicknesses.
        let lens = (0..<4).map { _ in (0.2 + 0.14 * rng.next()) * W }
        let ths = lens.map { max($0 / 13, 5 * pt) }
        // Fewer clouds when the band is short: each needs its own row with a gap.
        while count > 0 {
            let need = (0..<count).reduce(0.0) { $0 + height(ths[$1]) + 6 * pt }
            if need <= bandBottom - bandTop { break }
            count -= 1
        }
        guard count > 0 else { return [] }
        let slot = (bandBottom - bandTop) / Double(count)
        let flip = rng.next() < 0.5
        let gap = 10 * pt
        var out: [SIMD4<Float>] = []
        for k in 0..<count {
            let th = ths[k]
            let h = height(th)
            let slotTop = bandTop + Double(k) * slot
            let base = slotTop + h + (slot - h - 6 * pt) * rng.next()
            var len = lens[k]
            let left = (k % 2 == 0) != flip
            var cx = (left ? 0.16 + 0.2 * rng.next() : 0.62 + 0.24 * rng.next()) * W
            if let d = disc {
                let dx = Double(d.center.x) * W, dy = Double(d.center.y) * H, R = d.radius * W
                let crossesX = cx - len / 2 < dx + R + gap && cx + len / 2 > dx - R - gap
                let crossesY = base - h < dy + R + gap && base > dy - R - gap
                if crossesX && crossesY {
                    if base - h >= dy + R / 3, base <= dy + R + h {
                        // In front of the lower third: pass right across it.
                        let a = min(cx - len / 2, dx - R - gap * 2), b = max(cx + len / 2, dx + R + gap * 2)
                        cx = (a + b) / 2; len = b - a
                    } else {
                        // Beside it, on the side with more room (clouds may run off the edge).
                        let roomLeft = dx - R - gap + 0.12 * W, roomRight = W * 1.12 - (dx + R + gap)
                        if roomLeft >= roomRight {
                            len = min(len, roomLeft)
                            cx = dx - R - gap - len / 2
                        } else {
                            len = min(len, roomRight)
                            cx = dx + R + gap + len / 2
                        }
                        if len < 0.16 * W { continue }
                    }
                }
            }
            out.append(SIMD4(Float(cx), Float(base), Float(len), Float(th)))
        }
        return out
    }
}

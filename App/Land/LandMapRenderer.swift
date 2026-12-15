import CoreGraphics
import Foundation
import Metal
import SallyCore
import simd

/// Draws the relief map: the land as a mesh cast from the screen onto the ground, then the
/// rivers, roads and the trip trail draped over it.
nonisolated final class LandMapRenderer: @unchecked Sendable {
    let engine: LandEngine
    static let colorFormat: MTLPixelFormat = .bgra8Unorm
    static let depthFormat: MTLPixelFormat = .depth32Float
    static let sampleCount = 4
    static let meshColumns = 128
    static let meshRows = 256

    private let terrainPipeline: MTLRenderPipelineState
    private let linePipeline: MTLRenderPipelineState
    private let depthWrite: MTLDepthStencilState
    private let depthTest: MTLDepthStencilState
    private let lineBuffer: MTLBuffer?
    /// Instance ranges in `lineBuffer` by kind: highway, main road, river.
    private let lineRanges: [Range<Int>]
    private var trailBuffer: MTLBuffer?
    private var trailCount = 0

    init?(engine: LandEngine) {
        self.engine = engine
        let device = engine.device
        let lib = engine.library
        do {
            let t = MTLRenderPipelineDescriptor()
            t.vertexFunction = lib.makeFunction(name: "map_vs")
            t.fragmentFunction = lib.makeFunction(name: "map_fs")
            t.colorAttachments[0].pixelFormat = Self.colorFormat
            t.depthAttachmentPixelFormat = Self.depthFormat
            t.rasterSampleCount = Self.sampleCount
            terrainPipeline = try device.makeRenderPipelineState(descriptor: t)

            let l = MTLRenderPipelineDescriptor()
            l.vertexFunction = lib.makeFunction(name: "line_vs")
            l.fragmentFunction = lib.makeFunction(name: "line_fs")
            l.colorAttachments[0].pixelFormat = Self.colorFormat
            l.colorAttachments[0].isBlendingEnabled = true
            l.colorAttachments[0].sourceRGBBlendFactor = .one
            l.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            l.colorAttachments[0].sourceAlphaBlendFactor = .one
            l.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            l.depthAttachmentPixelFormat = Self.depthFormat
            l.rasterSampleCount = Self.sampleCount
            linePipeline = try device.makeRenderPipelineState(descriptor: l)
        } catch {
            LandEngine.log.error("map pipelines failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        let dw = MTLDepthStencilDescriptor()
        dw.depthCompareFunction = .less
        dw.isDepthWriteEnabled = true
        guard let w = device.makeDepthStencilState(descriptor: dw) else { return nil }
        depthWrite = w
        let dt = MTLDepthStencilDescriptor()
        dt.depthCompareFunction = .lessEqual
        dt.isDepthWriteEnabled = false
        guard let t = device.makeDepthStencilState(descriptor: dt) else { return nil }
        depthTest = t

        // Line segments, grouped by kind so each kind is one draw.
        var byKind: [[LineSegment]] = [[], [], []]
        for line in engine.lines {
            var along: Float = 0
            let k = Int(line.kind.rawValue)
            for i in 1..<line.points.count {
                let a = line.points[i - 1], b = line.points[i]
                byKind[k].append(LineSegment(a: a, b: b, along: along, kind: Float(k)))
                along += simd_length(b - a)
            }
        }
        var all: [LineSegment] = []
        var ranges: [Range<Int>] = []
        for k in 0..<3 {
            ranges.append(all.count..<(all.count + byKind[k].count))
            all += byKind[k]
        }
        lineRanges = ranges
        lineBuffer = all.isEmpty ? nil : device.makeBuffer(bytes: all, length: all.count * MemoryLayout<LineSegment>.stride)
    }

    /// Replaces the trail.
    func setTrail(_ coordinates: [Coordinate]) {
        guard coordinates.count >= 2 else { trailBuffer = nil; trailCount = 0; return }
        var segs: [LineSegment] = []
        var along: Float = 0
        var prev = SIMD2<Float>(LandGrid.point(coordinates[0]))
        for c in coordinates.dropFirst() {
            let p = SIMD2<Float>(LandGrid.point(c))
            guard simd_distance(p, prev) > 1e-3 else { continue }
            segs.append(LineSegment(a: prev, b: p, along: along, kind: 3))
            along += simd_distance(p, prev)
            prev = p
        }
        trailCount = segs.count
        trailBuffer = segs.isEmpty ? nil : engine.device.makeBuffer(bytes: segs, length: segs.count * MemoryLayout<LineSegment>.stride)
    }

    /// Encodes one frame into `pass` (which must have a multisampled colour and depth target).
    /// `pixelSize` is the drawable size; `pointScale` pixels per point.
    func encode(into commandBuffer: MTLCommandBuffer, pass: MTLRenderPassDescriptor, frame: LandMapFrame,
                light: LandLight, showsRoads: Bool, pixelSize: CGSize, pointScale: Double) {
        let inks = LandMapInks.map(light.mood)
        let cam = frame.camera
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u = MapUniforms()
        u.viewProjection = Self.float(frame.viewProjection)
        u.inverseViewProjection = Self.float(frame.inverseViewProjection)
        u.eye = SIMD4(SIMD3<Float>(frame.eye), Float(frame.zScale))
        u.sun = SIMD4(SIMD3<Float>(Self.mapLight(light)), 0)
        u.grid = SIMD4(Float(Self.meshColumns), Float(Self.meshRows), 0, engine.heightScale)
        let contourStep: Float = cam.spanKilometres < 30 ? 125 : cam.spanKilometres < 120 ? 250 : 500
        u.view = SIMD4(Float(pixelSize.width), Float(pixelSize.height), Float(pointScale), contourStep)
        let mTop: Float = 1.06, mBottom: Float = 1.5, mSide: Float = 1.12
        let cellAngle = Float(2 * atan(frame.tanHalfV)) * (mTop + mBottom) / 2 / Float(Self.meshRows - 1)
        u.margins = SIMD4(mSide, mTop, mBottom, cellAngle)
        u.waterInk = inks.water.simd
        u.waterEdge = inks.waterEdge.simd
        u.snowLit = inks.snowLit.simd
        u.snowShade = inks.snowShade.simd
        u.lit = (inks.lit[0].simd, inks.lit[1].simd, inks.lit[2].simd, inks.lit[3].simd)
        u.shade = (inks.shade[0].simd, inks.shade[1].simd, inks.shade[2].simd, inks.shade[3].simd)
        u.heights = SIMD4(430, 720, 1150, 1750)
        u.paper = SIMD4(inks.paperEdge.r, inks.paperEdge.g, inks.paperEdge.b, inks.paperEdgeAmount)
        u.contourShade = SIMD4(inks.contourShadow, cam.spanKilometres < 400 ? 1 : 0, 0, 0)

        enc.setRenderPipelineState(terrainPipeline)
        enc.setDepthStencilState(depthWrite)
        enc.setVertexBytes(&u, length: MemoryLayout<MapUniforms>.stride, index: 0)
        enc.setFragmentBytes(&u, length: MemoryLayout<MapUniforms>.stride, index: 0)
        enc.setVertexTexture(engine.heights, index: 0)
        enc.setFragmentTexture(engine.heights, index: 0)
        enc.setFragmentTexture(engine.water, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: (Self.meshColumns - 1) * (Self.meshRows - 1) * 6)

        // Lines.
        let s = Float(pointScale)
        let span = cam.spanKilometres
        var lu = LineUniforms()
        func fade(_ visibleBelow: Double, _ full: Double) -> Float {
            // Width grows in as the view narrows past `visibleBelow` toward `full`.
            if span >= visibleBelow { return 0 }
            if span <= full { return 1 }
            return Float((log(visibleBelow) - log(span)) / (log(visibleBelow) - log(full)))
        }
        let highway = fade(1300, 200), road = fade(140, 30), river = fade(160, 40)
        lu.width = SIMD4(highway * 1.15 * s, road * 0.75 * s, river * 0.7 * s, 2.7 * s)
        lu.casing = SIMD4(highway * 0.55 * s, 0, 0, 1.1 * s)
        lu.ink = (inks.highway.simd, inks.road.simd, inks.river.simd, inks.trail.simd)
        lu.casingInk = (inks.highwayCasing.simd, inks.road.simd, inks.river.simd, inks.trailRing.simd)
        lu.dots = SIMD4(10 * s, 2.7 * s, 3, Float(frame.distance * 0.004))
        enc.setRenderPipelineState(linePipeline)
        enc.setDepthStencilState(depthTest)
        enc.setVertexBytes(&u, length: MemoryLayout<MapUniforms>.stride, index: 0)
        enc.setVertexBytes(&lu, length: MemoryLayout<LineUniforms>.stride, index: 1)
        enc.setFragmentBytes(&lu, length: MemoryLayout<LineUniforms>.stride, index: 1)
        enc.setVertexTexture(engine.heights, index: 0)
        if showsRoads, let lineBuffer {
            enc.setVertexBuffer(lineBuffer, offset: 0, index: 2)
            // Rivers under roads under highways; each highway's casing goes down first, under
            // every core, so joins stay clean.
            for k in [2, 1, 0] where lu.width[k] > 0.05 && !lineRanges[k].isEmpty {
                let r = lineRanges[k]
                if lu.casing[k] > 0 {
                    var casing = lu
                    casing.width[k] = lu.width[k] + lu.casing[k]
                    casing.casing[k] = 0
                    casing.ink.0 = lu.casingInk.0
                    enc.setVertexBytes(&casing, length: MemoryLayout<LineUniforms>.stride, index: 1)
                    enc.setFragmentBytes(&casing, length: MemoryLayout<LineUniforms>.stride, index: 1)
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.count, baseInstance: r.lowerBound)
                    var core = lu
                    core.casing[k] = 0
                    enc.setVertexBytes(&core, length: MemoryLayout<LineUniforms>.stride, index: 1)
                    enc.setFragmentBytes(&core, length: MemoryLayout<LineUniforms>.stride, index: 1)
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.count, baseInstance: r.lowerBound)
                    enc.setVertexBytes(&lu, length: MemoryLayout<LineUniforms>.stride, index: 1)
                    enc.setFragmentBytes(&lu, length: MemoryLayout<LineUniforms>.stride, index: 1)
                } else {
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.count, baseInstance: r.lowerBound)
                }
            }
        }
        if let trailBuffer, trailCount > 0 {
            enc.setVertexBuffer(trailBuffer, offset: 0, index: 2)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: trailCount)
        }
        enc.endEncoding()
    }

    /// The light that shades the map: from the sun when it is up, kept between 30 and 45
    /// degrees so the relief always reads; from the moon, or the north-west, at night.
    static func mapLight(_ light: LandLight) -> SIMD3<Double> {
        switch light.mood {
        case .night:
            if let moon = light.moon, moon.altitude > 0 { return LandLight.vector(azimuth: moon.azimuth, altitude: 40) }
            return LandLight.vector(azimuth: 315, altitude: 40)
        default:
            return LandLight.vector(azimuth: light.sunAzimuth, altitude: min(max(light.sunAltitude, 30), 45))
        }
    }

    static func float(_ m: simd_double4x4) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4<Float>(m.columns.0), SIMD4<Float>(m.columns.1), SIMD4<Float>(m.columns.2), SIMD4<Float>(m.columns.3)))
    }

    /// The colour behind everything: open sea.
    static func clearColor(_ light: LandLight) -> MTLClearColor {
        let w = LandMapInks.map(light.mood).water
        return MTLClearColor(red: Double(w.r), green: Double(w.g), blue: Double(w.b), alpha: 1)
    }
}

/// Mirrors `LineSegment` in Land.msl.
nonisolated struct LineSegment {
    var a: SIMD2<Float>
    var b: SIMD2<Float>
    var along: Float
    var kind: Float
}

/// Mirrors `MapUniforms` in Land.msl.
nonisolated struct MapUniforms {
    var viewProjection = simd_float4x4()
    var inverseViewProjection = simd_float4x4()
    var eye = SIMD4<Float>(), sun = SIMD4<Float>(), grid = SIMD4<Float>(), view = SIMD4<Float>(), margins = SIMD4<Float>()
    var waterInk = SIMD4<Float>(), waterEdge = SIMD4<Float>(), snowLit = SIMD4<Float>(), snowShade = SIMD4<Float>()
    var lit = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var shade = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var heights = SIMD4<Float>(), paper = SIMD4<Float>(), contourShade = SIMD4<Float>()
}

/// Mirrors `LineUniforms` in Land.msl.
nonisolated struct LineUniforms {
    var width = SIMD4<Float>(), casing = SIMD4<Float>()
    var ink = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var casingInk = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var dots = SIMD4<Float>()
}

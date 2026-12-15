import CoreGraphics
import Foundation
import Metal
import os

/// The land, loaded once and shared: the GPU textures and pipelines that draw posters and the
/// map, and the half-resolution field the composer and the map's hit testing read on the CPU.
///
/// Loading happens off the main thread on first use. A missing or unreadable resource leaves
/// that part empty (flat sea, no lines), never a crash; `report` says what happened.
nonisolated final class LandEngine: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let posterPipeline: MTLRenderPipelineState
    /// The poster shader writing its depth layer (one float per pixel). Nil leaves posters flat
    /// under tilt.
    let depthPipeline: MTLRenderPipelineState?
    /// Draws a poster's land moved by the tilt (`parallax_fs`). Nil leaves posters flat.
    let parallaxPipeline: MTLRenderPipelineState?
    /// Turns the depth layer's inverse distances into nearness (`depth_nearness`).
    let nearnessPipeline: MTLComputePipelineState?
    let heights: MTLTexture
    /// The poster ray cast's pyramid of maximum heights: cells of 4 texels at level 0.
    let heightMax: MTLTexture
    let water: MTLTexture
    /// Texture value (0...1) to metres.
    let heightScale: Float
    let field: LandField
    let lines: [LandLine]
    let peaks: [LandPeak]
    let library: MTLLibrary
    /// True when the heights loaded; false means the land is drawn as flat sea.
    let hasLand: Bool
    let report: LoadReport

    struct LoadReport: Sendable, CustomStringConvertible {
        var milliseconds: Double
        var gpuBytes: Int
        var cpuBytes: Int
        var problems: [String]

        var description: String {
            let mb = { (b: Int) in String(format: "%.0f MB", Double(b) / 1_048_576) }
            let issues = problems.isEmpty ? "" : ", problems: " + problems.joined(separator: "; ")
            return String(format: "land loaded in %.0f ms, GPU %@, CPU %@", milliseconds, mb(gpuBytes), mb(cpuBytes)) + issues
        }
    }

    static let log = Logger(subsystem: "nz.malin.sally", category: "land")

    /// Where the resources are. Tests and the Mac harness can point this elsewhere.
    nonisolated(unsafe) static var resourceDirectory: URL? = {
        if let url = Bundle.main.url(forResource: "Land", withExtension: nil) { return url }
        return Bundle.main.resourceURL
    }()

    /// The shader source, bundled as text and compiled at run time.
    nonisolated(unsafe) static var shaderSource: () -> String? = {
        guard let url = Bundle.main.url(forResource: "Land", withExtension: "msl") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private static let loader = Loader()

    /// The shared engine, loading it on first use. Nil only when this device has no Metal.
    static func shared() async -> LandEngine? {
        await loader.engine()
    }

    /// The engine if it has already loaded.
    static var loaded: LandEngine? { loader.current }

    private final class Loader: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock<Task<LandEngine?, Never>?>(initialState: nil)
        private let done = OSAllocatedUnfairLock<LandEngine?>(initialState: nil)

        var current: LandEngine? { done.withLock { $0 } }

        func engine() async -> LandEngine? {
            let task = lock.withLock { state -> Task<LandEngine?, Never> in
                if let state { return state }
                let t = Task.detached(priority: .userInitiated) { () -> LandEngine? in
                    let e = LandEngine.load()
                    return e
                }
                state = t
                return t
            }
            let e = await task.value
            done.withLock { $0 = e }
            return e
        }
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, posterPipeline: MTLRenderPipelineState,
                 heights: MTLTexture, heightMax: MTLTexture, water: MTLTexture, heightScale: Float, field: LandField,
                 lines: [LandLine], peaks: [LandPeak], hasLand: Bool, report: LoadReport) {
        self.device = device
        self.queue = queue
        self.library = library
        self.posterPipeline = posterPipeline
        self.depthPipeline = try? Self.makePosterPipeline(device: device, library: library, format: .r32Float)
        let parallax = MTLRenderPipelineDescriptor()
        parallax.vertexFunction = library.makeFunction(name: "fullscreen_vs")
        parallax.fragmentFunction = library.makeFunction(name: "parallax_fs")
        parallax.colorAttachments[0].pixelFormat = .bgra8Unorm
        self.parallaxPipeline = try? device.makeRenderPipelineState(descriptor: parallax)
        self.nearnessPipeline = library.makeFunction(name: "depth_nearness").flatMap { try? device.makeComputePipelineState(function: $0) }
        self.heights = heights
        self.heightMax = heightMax
        self.water = water
        self.heightScale = heightScale
        self.field = field
        self.lines = lines
        self.peaks = peaks
        self.hasLand = hasLand
        self.report = report
    }

    /// Loads everything. Synchronous; call off the main thread.
    static func load(directory: URL? = resourceDirectory) -> LandEngine? {
        let start = Date()
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        var problems: [String] = []
        guard let source = shaderSource() else {
            log.error("land shader source missing")
            return nil
        }
        let library: MTLLibrary
        do {
            let options = MTLCompileOptions()
            options.mathMode = .fast
            library = try device.makeLibrary(source: source, options: options)
        } catch {
            log.error("land shader failed to compile: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard let poster = try? makePosterPipeline(device: device, library: library) else { return nil }

        // Heights: decoded tile by tile straight into the texture.
        var builder = LandFieldBuilder()
        var heightScale: Float = 65535.0 / 16.0
        var heightsTexture: MTLTexture?
        var hasLand = false
        if let url = directory?.appendingPathComponent("heights.bin"),
           let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let tex = makeTexture(device: device, format: .r16Unorm)
            var present = Set<Int>()
            do {
                var mpu: Float = 1.0 / 16.0
                // Peek the header for the unit, then stream tiles.
                let header = try LandDataReader.heights(data) { tile in
                    present.insert(tile.ty * 1000 + tile.tx)
                    tile.samples.withUnsafeBytes { raw in
                        tex?.replace(region: MTLRegionMake2D(tile.tx * 256, tile.ty * 256, 256, 256), mipmapLevel: 0,
                                     withBytes: raw.baseAddress!, bytesPerRow: 256 * 2)
                    }
                    builder.add(heights: tile, tileSize: 256, scale: 1)
                }
                mpu = header.metresPerUnit
                if header.width != LandGrid.width || header.height != LandGrid.height || header.tileSize != 256 {
                    problems.append("heights grid is \(header.width) x \(header.height), expected \(LandGrid.width) x \(LandGrid.height)")
                }
                heightScale = 65535 * mpu
                builder.scaleHeights(mpu)
                fillMissing(tex, present: present, bytesPerSample: 2, value: 0)
                heightsTexture = tex
                hasLand = !present.isEmpty
            } catch {
                problems.append("heights: \(error)")
                builder = LandFieldBuilder()
            }
        } else {
            problems.append("heights.bin missing")
        }

        var waterTexture: MTLTexture?
        if hasLand, let url = directory?.appendingPathComponent("water.bin"),
           let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let tex = makeTexture(device: device, format: .r8Unorm)
            var present = Set<Int>()
            do {
                _ = try LandDataReader.water(data) { tile in
                    present.insert(tile.ty * 1000 + tile.tx)
                    tile.samples.withUnsafeBytes { raw in
                        tex?.replace(region: MTLRegionMake2D(tile.tx * 256, tile.ty * 256, 256, 256), mipmapLevel: 0,
                                     withBytes: raw.baseAddress!, bytesPerRow: 256)
                    }
                    builder.add(water: tile, tileSize: 256)
                }
                fillMissing(tex, present: present, bytesPerSample: 1, value: 255)
                waterTexture = tex
            } catch {
                problems.append("water: \(error)")
            }
        } else if hasLand {
            problems.append("water.bin missing")
        }

        var lines: [LandLine] = []
        if let url = directory?.appendingPathComponent("lines.bin") {
            if let data = try? Data(contentsOf: url) {
                do { lines = try LandDataReader.lines(data) } catch { problems.append("lines: \(error)") }
            } else {
                problems.append("lines.bin missing")
            }
        }
        var peaks: [LandPeak] = []
        if let url = directory?.appendingPathComponent("peaks.json"), let data = try? Data(contentsOf: url) {
            peaks = (try? LandDataReader.peaks(data)) ?? []
        }

        return finish(device: device, queue: queue, library: library, poster: poster,
                      heights: heightsTexture, water: waterTexture, heightScale: heightScale,
                      field: hasLand ? builder.build() : .empty, lines: lines, peaks: peaks,
                      hasLand: hasLand, problems: problems, start: start)
    }

    /// Builds an engine from a raw height grid in memory (UInt16, sixteenths of a metre, the
    /// full grid) and an optional water byte grid. For the Mac render harness and tests.
    static func make(rawHeights: [UInt16], rawWater: [UInt8]?, metresPerUnit: Float = 1.0 / 16.0) -> LandEngine? {
        let start = Date()
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let source = shaderSource(),
              let library = try? device.makeLibrary(source: source, options: nil),
              let poster = try? makePosterPipeline(device: device, library: library) else { return nil }
        let w = LandGrid.width, h = LandGrid.height
        guard rawHeights.count == w * h else { return nil }
        let ht = makeTexture(device: device, format: .r16Unorm)
        rawHeights.withUnsafeBytes { ht?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 2) }
        var builder = LandFieldBuilder()
        var tile = [UInt16](repeating: 0, count: 256 * 256)
        var wtile = [UInt8](repeating: 0, count: 256 * 256)
        let wt = rawWater.map { water -> MTLTexture? in
            let t = makeTexture(device: device, format: .r8Unorm)
            water.withUnsafeBytes { t?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w) }
            return t
        } ?? nil
        for ty in 0..<(h / 256) {
            for tx in 0..<(w / 256) {
                for y in 0..<256 {
                    for x in 0..<256 { tile[y * 256 + x] = rawHeights[(ty * 256 + y) * w + tx * 256 + x] }
                }
                builder.add(heights: LandTile(tx: tx, ty: ty, samples: tile), tileSize: 256, scale: metresPerUnit)
                if let rawWater {
                    for y in 0..<256 {
                        for x in 0..<256 { wtile[y * 256 + x] = rawWater[(ty * 256 + y) * w + tx * 256 + x] }
                    }
                    builder.add(water: LandTile(tx: tx, ty: ty, samples: wtile), tileSize: 256)
                }
            }
        }
        return finish(device: device, queue: queue, library: library, poster: poster, heights: ht, water: wt,
                      heightScale: 65535 * metresPerUnit, field: builder.build(), lines: [], peaks: [],
                      hasLand: true, problems: [], start: start)
    }

    private static func finish(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, poster: MTLRenderPipelineState,
                               heights: MTLTexture?, water: MTLTexture?, heightScale: Float, field: LandField,
                               lines: [LandLine], peaks: [LandPeak], hasLand: Bool, problems: [String], start: Date) -> LandEngine? {
        // Missing pieces become one-texel textures: height 0 (sea level) and open sea.
        let h = heights ?? tinyTexture(device: device, format: .r16Unorm, bytes: [0, 0])
        let w = water ?? tinyTexture(device: device, format: .r8Unorm, bytes: [255])
        guard let h, let w else { return nil }
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            if h.mipmapLevelCount > 1 { blit.generateMipmaps(for: h) }
            if w.mipmapLevelCount > 1 { blit.generateMipmaps(for: w) }
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        guard let m = makeHeightMax(device: device, queue: queue, library: library, heights: h) else { return nil }
        let gpu = h.allocatedSize + w.allocatedSize + m.allocatedSize
        let cpu = field.heights.count * 4 + field.water.count + lines.reduce(0) { $0 + $1.points.count * 8 }
        let report = LoadReport(milliseconds: Date().timeIntervalSince(start) * 1000, gpuBytes: gpu, cpuBytes: cpu, problems: problems)
        log.info("\(report.description, privacy: .public)")
        return LandEngine(device: device, queue: queue, library: library, posterPipeline: poster,
                          heights: h, heightMax: m, water: w, heightScale: heightScale, field: field,
                          lines: lines, peaks: peaks, hasLand: hasLand, report: report)
    }

    /// Builds the maximum-height pyramid on the GPU: level 0 from the heights, then each level
    /// from the one below.
    private static func makeHeightMax(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, heights: MTLTexture) -> MTLTexture? {
        guard let baseFn = library.makeFunction(name: "height_max_base"),
              let reduceFn = library.makeFunction(name: "height_max_reduce"),
              let base = try? device.makeComputePipelineState(function: baseFn),
              let reduce = try? device.makeComputePipelineState(function: reduceFn) else { return nil }
        let w = max(1, (heights.width + 3) / 4), h = max(1, (heights.height + 3) / 4)
        var levels = 1
        while levels < 6, max(w, h) >> levels >= 1 { levels += 1 }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: w, height: h, mipmapped: true)
        d.mipmapLevelCount = levels
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .private
        guard let tex = device.makeTexture(descriptor: d),
              let cb = queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else { return nil }
        func run(_ pipeline: MTLComputePipelineState, from source: MTLTexture, to level: Int) {
            guard let view = tex.makeTextureView(pixelFormat: .r16Unorm, textureType: .type2D,
                                                 levels: level..<(level + 1), slices: 0..<1) else { return }
            enc.setComputePipelineState(pipeline)
            enc.setTexture(source, index: 0)
            enc.setTexture(view, index: 1)
            let group = MTLSize(width: 16, height: 16, depth: 1)
            let grid = MTLSize(width: (view.width + 15) / 16, height: (view.height + 15) / 16, depth: 1)
            enc.dispatchThreadgroups(grid, threadsPerThreadgroup: group)
        }
        run(base, from: heights, to: 0)
        for level in 1..<levels {
            guard let below = tex.makeTextureView(pixelFormat: .r16Unorm, textureType: .type2D,
                                                  levels: (level - 1)..<level, slices: 0..<1) else { return nil }
            run(reduce, from: below, to: level)
        }
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else { return nil }
        return tex
    }

    private static func makePosterPipeline(device: MTLDevice, library: MTLLibrary,
                                           format: MTLPixelFormat = .rgba8Unorm) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "fullscreen_vs")
        d.fragmentFunction = library.makeFunction(name: "poster_fs")
        d.colorAttachments[0].pixelFormat = format
        return try device.makeRenderPipelineState(descriptor: d)
    }

    private static func makeTexture(device: MTLDevice, format: MTLPixelFormat) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: LandGrid.width, height: LandGrid.height, mipmapped: true)
        d.usage = [.shaderRead]
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)
    }

    private static func fillMissing(_ tex: MTLTexture?, present: Set<Int>, bytesPerSample: Int, value: UInt8) {
        guard let tex else { return }
        let blank = [UInt8](repeating: value, count: 256 * 256 * bytesPerSample)
        blank.withUnsafeBytes { raw in
            for ty in 0..<(LandGrid.height / 256) {
                for tx in 0..<(LandGrid.width / 256) where !present.contains(ty * 1000 + tx) {
                    tex.replace(region: MTLRegionMake2D(tx * 256, ty * 256, 256, 256), mipmapLevel: 0,
                                withBytes: raw.baseAddress!, bytesPerRow: 256 * bytesPerSample)
                }
            }
        }
    }

    private static func tinyTexture(device: MTLDevice, format: MTLPixelFormat, bytes: [UInt8]) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: 1, height: 1, mipmapped: false)
        let t = device.makeTexture(descriptor: d)
        bytes.withUnsafeBytes { t?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: bytes.count) }
        return t
    }
}

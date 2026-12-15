import Compression
import Foundation

// The land resources in App/Resources/Land, written by Tools/pipeline. All little-endian;
// "deflate" is raw deflate (zlib without its header), which is Compression's COMPRESSION_ZLIB.
//
// heights.bin  "SLH1", UInt32 width, height, tileSize, Float32 metresPerUnit, UInt32 tileCount,
//              then per tile UInt16 tx, ty, UInt32 byteCount, deflate bytes. Samples are UInt16
//              units of height, row by row, each the zigzag difference from the sample to its
//              left (first column: from the one above; first sample: from 0), split into a low
//              byte plane then a high byte plane. Missing tiles are sea level.
// water.bin    "SLW1", UInt32 width, height, tileSize, tileCount, then tiles as above with one
//              byte per sample and no differencing: signed distance to the nearest water edge,
//              128 on the edge, above 128 inside water, 16 steps per grid unit. Missing tiles
//              are open sea (255).
// lines.bin    "SLL1", UInt32 lineCount, then per line UInt8 kind (0 state highway, 1 main road,
//              2 river), UInt16 pointCount, pointCount pairs of Float32 gx, gy.
// peaks.json   {"version":1,"peaks":[{"name","lat","lon","ele"}]}, most prominent first.

nonisolated enum LandDataError: Error, CustomStringConvertible {
    case missing(String)
    case malformed(String)

    var description: String {
        switch self {
        case .missing(let name): "missing land resource \(name)"
        case .malformed(let why): "unreadable land resource: \(why)"
        }
    }
}

/// One decoded tile of a tiled field.
nonisolated struct LandTile<Sample: Sendable>: Sendable {
    let tx: Int
    let ty: Int
    let samples: [Sample]
}

/// The header of a tiled field as read from disk.
nonisolated struct LandTiledHeader: Sendable {
    let width: Int
    let height: Int
    let tileSize: Int
    /// For heights: metres per unit of the stored samples. 1 for water.
    let metresPerUnit: Float
}

/// A polyline over the land in grid units.
nonisolated struct LandLine: Sendable {
    enum Kind: UInt8, Sendable { case stateHighway = 0, mainRoad = 1, river = 2 }
    let kind: Kind
    let points: [SIMD2<Float>]
}

/// A named summit.
nonisolated struct LandPeak: Sendable, Decodable {
    let name: String
    let lat: Double
    let lon: Double
    let ele: Double
}

nonisolated enum LandDataReader {
    /// Reads heights.bin, handing each decoded tile to `visit` as it goes, so the whole grid
    /// never sits in memory at once. Returns the header with no tiles.
    static func heights(_ data: Data, visit: (LandTile<UInt16>) -> Void) throws -> LandTiledHeader {
        var r = ByteReader(data)
        guard r.magic() == "SLH1" else { throw LandDataError.malformed("heights magic") }
        let width = Int(try r.u32()), height = Int(try r.u32()), tileSize = Int(try r.u32())
        let mpu = try r.f32()
        let count = Int(try r.u32())
        guard tileSize > 0, width % tileSize == 0, height % tileSize == 0, count <= (width / tileSize) * (height / tileSize)
        else { throw LandDataError.malformed("heights header") }
        let n = tileSize * tileSize
        for _ in 0..<count {
            let tx = Int(try r.u16()), ty = Int(try r.u16())
            let bytes = Int(try r.u32())
            let raw = try inflate(r.take(bytes), expected: n * 2)
            var out = [UInt16](repeating: 0, count: n)
            raw.withUnsafeBufferPointer { src in
                out.withUnsafeMutableBufferPointer { dst in
                    for i in 0..<n {
                        let z = UInt16(src[i]) | UInt16(src[n + i]) << 8
                        // Zigzag: 0, -1, 1, -2, ... stored as 0, 1, 2, 3, ...
                        let delta = (z >> 1) ^ (0 &- (z & 1))
                        let x = i % tileSize
                        let previous: UInt16 = i == 0 ? 0 : (x == 0 ? dst[i - tileSize] : dst[i - 1])
                        dst[i] = previous &+ delta
                    }
                }
            }
            guard tx * tileSize < width, ty * tileSize < height else { throw LandDataError.malformed("heights tile out of range") }
            visit(LandTile(tx: tx, ty: ty, samples: out))
        }
        return LandTiledHeader(width: width, height: height, tileSize: tileSize, metresPerUnit: mpu)
    }

    /// Reads water.bin, handing each decoded tile to `visit`. Returns the header with no tiles.
    static func water(_ data: Data, visit: (LandTile<UInt8>) -> Void) throws -> LandTiledHeader {
        var r = ByteReader(data)
        guard r.magic() == "SLW1" else { throw LandDataError.malformed("water magic") }
        let width = Int(try r.u32()), height = Int(try r.u32()), tileSize = Int(try r.u32())
        let count = Int(try r.u32())
        guard tileSize > 0, width % tileSize == 0, height % tileSize == 0, count <= (width / tileSize) * (height / tileSize)
        else { throw LandDataError.malformed("water header") }
        let n = tileSize * tileSize
        for _ in 0..<count {
            let tx = Int(try r.u16()), ty = Int(try r.u16())
            let bytes = Int(try r.u32())
            let raw = try inflate(r.take(bytes), expected: n)
            guard tx * tileSize < width, ty * tileSize < height else { throw LandDataError.malformed("water tile out of range") }
            visit(LandTile(tx: tx, ty: ty, samples: raw))
        }
        return LandTiledHeader(width: width, height: height, tileSize: tileSize, metresPerUnit: 1)
    }

    /// Reads lines.bin.
    static func lines(_ data: Data) throws -> [LandLine] {
        var r = ByteReader(data)
        guard r.magic() == "SLL1" else { throw LandDataError.malformed("lines magic") }
        let count = Int(try r.u32())
        var lines: [LandLine] = []
        lines.reserveCapacity(count)
        for _ in 0..<count {
            let kindRaw = try r.u8()
            let n = Int(try r.u16())
            var pts: [SIMD2<Float>] = []
            pts.reserveCapacity(n)
            for _ in 0..<n { pts.append(SIMD2(try r.f32(), try r.f32())) }
            if let kind = LandLine.Kind(rawValue: kindRaw), n >= 2 { lines.append(LandLine(kind: kind, points: pts)) }
        }
        return lines
    }

    /// Reads peaks.json.
    static func peaks(_ data: Data) throws -> [LandPeak] {
        struct File: Decodable { let peaks: [LandPeak] }
        return try JSONDecoder().decode(File.self, from: data).peaks
    }

    private static func inflate(_ input: Data, expected: Int) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: expected)
        let written = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            out.withUnsafeMutableBufferPointer { dst in
                guard let s = src.bindMemory(to: UInt8.self).baseAddress, let d = dst.baseAddress else { return 0 }
                return compression_decode_buffer(d, expected, s, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { throw LandDataError.malformed("tile inflated to \(written) of \(expected) bytes") }
        return out
    }
}

/// Little-endian reads over a Data, bounds checked.
nonisolated private struct ByteReader {
    let data: Data
    var offset: Int

    init(_ data: Data) {
        self.data = data
        offset = data.startIndex
    }

    mutating func magic() -> String {
        guard let d = try? take(4) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    mutating func take(_ n: Int) throws -> Data {
        guard n >= 0, offset + n <= data.endIndex else { throw LandDataError.malformed("truncated") }
        defer { offset += n }
        return data.subdata(in: offset..<offset + n)
    }

    private mutating func scalar<T: FixedWidthInteger>(_: T.Type) throws -> T {
        let size = MemoryLayout<T>.size
        guard offset + size <= data.endIndex else { throw LandDataError.malformed("truncated") }
        var v: T = 0
        withUnsafeMutableBytes(of: &v) { dst in
            data.copyBytes(to: dst.bindMemory(to: UInt8.self), from: offset..<offset + size)
        }
        offset += size
        return T(littleEndian: v)
    }

    mutating func u8() throws -> UInt8 { try scalar(UInt8.self) }
    mutating func u16() throws -> UInt16 { try scalar(UInt16.self) }
    mutating func u32() throws -> UInt32 { try scalar(UInt32.self) }
    mutating func f32() throws -> Float { Float(bitPattern: try scalar(UInt32.self)) }
}

/// The land on the CPU at half resolution, for composing posters and for picking points on the
/// map. Heights are metres; water is the signed distance in grid units (positive in water).
nonisolated struct LandField: Sendable {
    /// Grid units per sample.
    static let step = 2
    let width: Int
    let height: Int
    let heights: [Float]
    let water: [Int8]

    static let empty = LandField(width: 1, height: 1, heights: [0], water: [8])

    /// Height in metres at a grid position, bilinear; 0 outside the grid.
    func height(_ p: SIMD2<Double>) -> Double {
        let x = p.x / Double(Self.step) - 0.5, y = p.y / Double(Self.step) - 0.5
        guard x >= 0, y >= 0, x < Double(width - 1), y < Double(height - 1) else { return 0 }
        let ix = Int(x), iy = Int(y)
        let fx = Float(x - Double(ix)), fy = Float(y - Double(iy))
        let i = iy * width + ix
        let a = heights[i], b = heights[i + 1], c = heights[i + width], d = heights[i + width + 1]
        return Double((a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy)
    }

    /// Nearest-sample height, cheaper, for coarse scans.
    @inline(__always)
    func heightFast(_ x: Double, _ y: Double) -> Float {
        let ix = Int(x) >> 1, iy = Int(y) >> 1
        guard x >= 0, y >= 0, ix < width, iy < height else { return 0 }
        return heights[iy * width + ix]
    }

    /// True in water (sea or lake), and everywhere outside the grid.
    @inline(__always)
    func isWater(_ x: Double, _ y: Double) -> Bool {
        let ix = Int(x) >> 1, iy = Int(y) >> 1
        guard x >= 0, y >= 0, ix < width, iy < height else { return true }
        return water[iy * width + ix] > 0
    }

    /// The heights and water read through raw buffers, for hot loops: no reference counting
    /// per sample, so many threads can scan the field at once.
    func withSamples<R>(_ body: (Samples) -> R) -> R {
        heights.withUnsafeBufferPointer { h in
            water.withUnsafeBufferPointer { w in body(Samples(width: width, height: height, heights: h, water: w)) }
        }
    }

    struct Samples {
        let width: Int
        let height: Int
        let heights: UnsafeBufferPointer<Float>
        let water: UnsafeBufferPointer<Int8>

        /// As `LandField.heightFast`.
        @inline(__always)
        func heightFast(_ x: Double, _ y: Double) -> Float {
            let ix = Int(x) >> 1, iy = Int(y) >> 1
            guard x >= 0, y >= 0, ix < width, iy < height else { return 0 }
            return heights[iy * width + ix]
        }

        /// As `LandField.isWater`.
        @inline(__always)
        func isWater(_ x: Double, _ y: Double) -> Bool {
            let ix = Int(x) >> 1, iy = Int(y) >> 1
            guard x >= 0, y >= 0, ix < width, iy < height else { return true }
            return water[iy * width + ix] > 0
        }
    }

    /// Signed distance to the water edge in grid units at a sample.
    func waterDistance(_ p: SIMD2<Double>) -> Double {
        let ix = Int(p.x) >> 1, iy = Int(p.y) >> 1
        guard p.x >= 0, p.y >= 0, ix < width, iy < height else { return 8 }
        return Double(water[iy * width + ix]) / 8
    }

}

/// Builds a `LandField` tile by tile.
nonisolated struct LandFieldBuilder {
    private let width = LandGrid.width / LandField.step
    private let height = LandGrid.height / LandField.step
    private var heights: [Float]
    private var water: [Int8]
    private var sawWater = false

    init() {
        heights = [Float](repeating: 0, count: width * height)
        // Open sea until a water tile says otherwise.
        water = [Int8](repeating: 127, count: width * height)
    }

    /// Adds a height tile; `scale` is metres per stored unit.
    mutating func add(heights tile: LandTile<UInt16>, tileSize t: Int, scale: Float) {
        let half = t / LandField.step
        let ox = tile.tx * half, oy = tile.ty * half
        let w = width, h = height
        tile.samples.withUnsafeBufferPointer { s in
            heights.withUnsafeMutableBufferPointer { out in
                for y in 0..<half where oy + y < h {
                    for x in 0..<half where ox + x < w {
                        let i = (y * 2) * t + x * 2
                        let sum = Float(s[i]) + Float(s[i + 1]) + Float(s[i + t]) + Float(s[i + t + 1])
                        out[(oy + y) * w + ox + x] = sum * 0.25 * scale
                    }
                }
            }
        }
    }

    /// Adds a water tile (signed distance, 128 on the edge, 16 steps per grid unit).
    mutating func add(water tile: LandTile<UInt8>, tileSize t: Int) {
        sawWater = true
        let half = t / LandField.step
        let ox = tile.tx * half, oy = tile.ty * half
        let w = width, h = height
        tile.samples.withUnsafeBufferPointer { s in
            water.withUnsafeMutableBufferPointer { out in
                for y in 0..<half where oy + y < h {
                    for x in 0..<half where ox + x < w {
                        let v = Int(s[(y * 2) * t + x * 2]) - 128
                        out[(oy + y) * w + ox + x] = Int8(clamping: v / 2)
                    }
                }
            }
        }
    }

    /// Heights were added in stored units; multiply them into metres.
    mutating func scaleHeights(_ scale: Float) {
        guard scale != 1 else { return }
        heights.withUnsafeMutableBufferPointer { h in
            for i in h.indices { h[i] *= scale }
        }
    }

    /// The field. Without any water tiles, land is wherever there is height.
    func build() -> LandField {
        var water = water
        if !sawWater {
            for i in 0..<heights.count { water[i] = heights[i] > 0.5 ? -127 : 127 }
        }
        return LandField(width: width, height: height, heights: heights, water: water)
    }
}

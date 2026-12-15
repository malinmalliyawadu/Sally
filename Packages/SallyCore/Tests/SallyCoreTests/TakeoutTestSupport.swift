import Compression
import Foundation
@testable import SallyCore

/// Builds ZIP archives in memory, so tests control every byte: names, flags, ZIP64 records,
/// data descriptors, and deliberate lies in the headers.
struct TestZip {
    struct File {
        var name: String
        var data: Data
        var deflate = true
        /// Sets general purpose flag bit 11 (name is UTF-8).
        var utf8Flag = true
        /// Name bytes written as is, overriding `name`.
        var rawName: [UInt8]?
        /// Writes 0xFFFFFFFF sizes and offset with the real values in a ZIP64 extra field.
        var zip64 = false
        /// Sets flag bit 3 and writes zero sizes in the local header plus a data descriptor.
        var dataDescriptor = false
        /// Overrides the uncompressed size written to the central directory.
        var declaredSize: UInt64?
        var encrypted = false
        var method: UInt16?

        init(_ name: String, _ text: String, deflate: Bool = true) {
            self.name = name
            self.data = Data(text.utf8)
            self.deflate = deflate
        }

        init(_ name: String, data: Data, deflate: Bool = true) {
            self.name = name
            self.data = data
            self.deflate = deflate
        }
    }

    static func build(_ files: [File], comment: [UInt8] = [], zip64Directory: Bool = false, disk: UInt16 = 0) -> Data {
        var out = Data()
        var central = Data()
        for file in files {
            let nameBytes = file.rawName ?? Array(file.name.utf8)
            let deflated = file.deflate ? deflate(file.data) : nil
            let compressed = deflated ?? file.data
            let method: UInt16 = file.method ?? (deflated == nil ? 0 : 8)
            let crc = CRC32.checksum(file.data)
            var flags: UInt16 = 0
            if file.utf8Flag { flags |= 0x0800 }
            if file.dataDescriptor { flags |= 0x0008 }
            if file.encrypted { flags |= 0x0001 }
            let offset = UInt64(out.count)
            let usize = file.declaredSize ?? UInt64(file.data.count)

            // Local header
            out.u32(0x0403_4B50); out.u16(20); out.u16(flags); out.u16(method); out.u16(0); out.u16(0)
            if file.dataDescriptor {
                out.u32(0); out.u32(0); out.u32(0)
            } else {
                out.u32(crc); out.u32(UInt32(truncatingIfNeeded: compressed.count)); out.u32(UInt32(truncatingIfNeeded: usize))
            }
            out.u16(UInt16(nameBytes.count)); out.u16(0)
            out.append(contentsOf: nameBytes)
            out.append(compressed)
            if file.dataDescriptor {
                out.u32(0x0807_4B50); out.u32(crc); out.u32(UInt32(compressed.count)); out.u32(UInt32(truncatingIfNeeded: usize))
            }

            // Central directory record
            var extra = Data()
            if file.zip64 {
                extra.u16(0x0001); extra.u16(24); extra.u64(usize); extra.u64(UInt64(compressed.count)); extra.u64(offset)
            }
            central.u32(0x0201_4B50); central.u16(0x031E); central.u16(file.zip64 ? 45 : 20)
            central.u16(flags); central.u16(method); central.u16(0); central.u16(0); central.u32(crc)
            central.u32(file.zip64 ? 0xFFFF_FFFF : UInt32(compressed.count))
            central.u32(file.zip64 ? 0xFFFF_FFFF : UInt32(truncatingIfNeeded: usize))
            central.u16(UInt16(nameBytes.count)); central.u16(UInt16(extra.count)); central.u16(0)
            central.u16(disk); central.u16(0); central.u32(0)
            central.u32(file.zip64 ? 0xFFFF_FFFF : UInt32(offset))
            central.append(contentsOf: nameBytes)
            central.append(extra)
        }
        let directoryOffset = UInt64(out.count)
        out.append(central)
        if zip64Directory {
            let zip64Offset = UInt64(out.count)
            out.u32(0x0606_4B50); out.u64(44); out.u16(45); out.u16(45); out.u32(UInt32(disk)); out.u32(UInt32(disk))
            out.u64(UInt64(files.count)); out.u64(UInt64(files.count)); out.u64(UInt64(central.count)); out.u64(directoryOffset)
            out.u32(0x0706_4B50); out.u32(0); out.u64(zip64Offset); out.u32(1)
        }
        out.u32(0x0605_4B50); out.u16(disk); out.u16(disk)
        let count: UInt16 = zip64Directory ? 0xFFFF : UInt16(files.count)
        out.u16(count); out.u16(count)
        out.u32(zip64Directory ? 0xFFFF_FFFF : UInt32(central.count))
        out.u32(zip64Directory ? 0xFFFF_FFFF : UInt32(directoryOffset))
        out.u16(UInt16(comment.count))
        out.append(contentsOf: comment)
        return out
    }

    /// Raw DEFLATE via the system Compression framework. Nil for empty input.
    static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let capacity = data.count + 1024
        var output = Data(count: capacity)
        let written = output.withUnsafeMutableBytes { dst -> Int in
            data.withUnsafeBytes { src -> Int in
                guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                      let s = src.bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_encode_buffer(d, capacity, s, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return output.prefix(written)
    }
}

extension Data {
    mutating func u16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func u32(_ v: UInt32) { for s in stride(from: 0, to: 32, by: 8) { append(UInt8((v >> UInt32(s)) & 0xFF)) } }
    mutating func u64(_ v: UInt64) { for s in stride(from: 0, to: 64, by: 8) { append(UInt8((v >> UInt64(s)) & 0xFF)) } }
}

/// The inverse of `S2Cell.center`, for round-trip tests only: the leaf cell id of a point.
func s2LeafID(lat: Double, lon: Double) -> UInt64 {
    let la = lat * .pi / 180, lo = lon * .pi / 180
    let p = (cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
    let a = [abs(p.0), abs(p.1), abs(p.2)]
    var face = a.firstIndex(of: a.max() ?? 0) ?? 0
    if [p.0, p.1, p.2][face] < 0 { face += 3 }
    let (u, v): (Double, Double) = switch face {
    case 0: (p.1 / p.0, p.2 / p.0)
    case 1: (-p.0 / p.1, p.2 / p.1)
    case 2: (-p.0 / p.2, -p.1 / p.2)
    case 3: (p.2 / p.0, p.1 / p.0)
    case 4: (p.2 / p.1, -p.0 / p.1)
    default: (-p.1 / p.2, -p.0 / p.2)
    }
    func st(_ u: Double) -> Double { u >= 0 ? 0.5 * (1 + 3 * u).squareRoot() : 1 - 0.5 * (1 - 3 * u).squareRoot() }
    let maxIndex = Double((1 << 30) - 1)
    let i = UInt64(min(maxIndex, max(0, (st(u) * Double(1 << 30)).rounded(.down))))
    let j = UInt64(min(maxIndex, max(0, (st(v) * Double(1 << 30)).rounded(.down))))
    let positionToIJ = [[0, 1, 3, 2], [0, 2, 3, 1], [3, 2, 0, 1], [3, 1, 0, 2]]
    let positionToOrientation = [1, 0, 0, 3]
    var orientation = face & 1
    var bits: UInt64 = 0
    for k in 0..<30 {
        let ij = Int(((i >> UInt64(29 - k)) & 1) << 1 | ((j >> UInt64(29 - k)) & 1))
        let position = positionToIJ[orientation].firstIndex(of: ij) ?? 0
        bits = bits << 2 | UInt64(position)
        orientation ^= positionToOrientation[position]
    }
    return UInt64(face) << 61 | bits << 1 | 1
}

/// Fixture bytes by path under Fixtures.
func fixtureData(_ path: String) throws -> Data {
    try Data(contentsOf: fixtureURL(path))
}

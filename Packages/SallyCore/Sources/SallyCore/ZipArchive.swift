import Compression
import Foundation

// A small, defensive, read-only ZIP reader. iOS has no public unzip API and Sally takes no
// third-party dependencies, so this reads the archives Google Takeout produces.
//
// What it does:
//   - Reads the central directory (ZIP64 included) and lists entries with their sizes.
//   - Returns one entry's bytes on request: stored (method 0) or deflated (method 8, raw
//     DEFLATE through the system Compression framework), CRC-32 checked.
//   - Decodes names as UTF-8 when the archive says so (flag bit 11), otherwise as CP437,
//     then normalises them (forward slashes, no leading slash, no "." or ".." segments,
//     Unicode NFC) so a macron spelt either way compares equal.
//
// What it refuses, with a typed error instead of a crash:
//   - entries larger than `Limits.maxEntrySize` (checked before any allocation, and again
//     while inflating, so a lying header cannot balloon memory)
//   - central directories larger than `Limits.maxCentralDirectorySize` or with more than
//     `Limits.maxEntryCount` entries, and entry counts the directory cannot physically hold
//   - encrypted entries, other compression methods, multi-disk (spanned) archives
//   - every offset and length is bounds-checked, so truncated or corrupt input fails cleanly.
//
// It never writes to disk and never extracts, so there is no path traversal to defend
// against; names are still normalised because callers match on them.
//
// Reference: PKWARE APPNOTE.TXT 6.3.10, sections 4.3 (structure) and 4.5.3 (ZIP64 extra).

/// Why a ZIP archive or one of its entries could not be read.
public enum ZipError: Error, Hashable, Sendable {
    /// No end of central directory record: not a ZIP file, or cut off before its end.
    case notAZipArchive
    /// A structure points past the end of the data: the file is truncated or corrupt.
    case truncated
    /// A structure is internally inconsistent. The string says which, for logs.
    case corrupt(String)
    /// The archive spans several disks (`.z01`, `.z02` ...). Not supported.
    case multiDiskArchive
    case tooManyEntries(UInt64)
    case centralDirectoryTooLarge(UInt64)
    /// The entry's uncompressed size is over `Limits.maxEntrySize`.
    case entryTooLarge(name: String, size: UInt64)
    case encryptedEntry(name: String)
    case unsupportedCompression(name: String, method: UInt16)
    /// The entry inflated to a different size than the directory declared.
    case sizeMismatch(name: String)
    case checksumMismatch(name: String)
    /// The file could not be opened or read. The string is the system's reason.
    case unreadable(String)
}

/// A read-only view of a ZIP archive held in memory or on disk.
///
/// Opening reads only the end-of-central-directory record and the central directory.
/// Entry contents are read one at a time with `data(for:)`, so memory stays bounded by
/// the largest entry you ask for, never by the archive.
public struct ZipArchive: Sendable {
    public struct Limits: Hashable, Sendable {
        /// Largest uncompressed entry `data(for:)` will return.
        public var maxEntrySize: UInt64
        /// Largest central directory accepted, in bytes.
        public var maxCentralDirectorySize: UInt64
        /// Most entries accepted.
        public var maxEntryCount: UInt64

        public init(maxEntrySize: UInt64, maxCentralDirectorySize: UInt64, maxEntryCount: UInt64) {
            self.maxEntrySize = maxEntrySize
            self.maxCentralDirectorySize = maxCentralDirectorySize
            self.maxEntryCount = maxEntryCount
        }

        /// 64 MB per entry, a 64 MB directory and 500,000 entries: far above any Takeout
        /// of saved places, far below anything that would hurt a phone.
        public static let `default` = Limits(
            maxEntrySize: 64 << 20, maxCentralDirectorySize: 64 << 20, maxEntryCount: 500_000
        )
    }

    public struct Entry: Hashable, Sendable {
        /// Normalised path inside the archive, for example "Takeout/Saved/Want to go.csv".
        public let name: String
        public let compressedSize: UInt64
        public let uncompressedSize: UInt64
        /// 0 stored, 8 deflated. Others are listed but cannot be read.
        public let method: UInt16
        public let crc32: UInt32
        public let isEncrypted: Bool
        /// Offset of the local file header from the start of the archive.
        let localHeaderOffset: UInt64

        /// The last path component, for example "Want to go.csv".
        public var fileName: String {
            name.split(separator: "/").last.map(String.init) ?? name
        }
    }

    /// Every file entry, in central-directory order. Directory entries are left out.
    public let entries: [Entry]
    public let limits: Limits
    private let source: any ZipByteSource

    /// Opens an archive held in memory.
    public init(data: Data, limits: Limits = .default) throws(ZipError) {
        try self.init(source: ZipDataSource(data), limits: limits)
    }

    /// Opens an archive on disk. Reads only the parts it needs, so a multi-gigabyte
    /// Takeout archive costs no more memory than a small one.
    public init(url: URL, limits: Limits = .default) throws(ZipError) {
        try self.init(source: ZipFileSource(url: url), limits: limits)
    }

    private init(source: any ZipByteSource, limits: Limits) throws(ZipError) {
        self.source = source
        self.limits = limits
        self.entries = try Self.readCentralDirectory(source, limits: limits)
    }

    /// The first entry with exactly this normalised name.
    public func entry(named name: String) -> Entry? {
        let wanted = ZipName.normalise(name)
        return entries.first { $0.name == wanted }
    }

    /// The uncompressed bytes of an entry.
    public func data(for entry: Entry) throws(ZipError) -> Data {
        if entry.isEncrypted { throw .encryptedEntry(name: entry.name) }
        guard entry.method == 0 || entry.method == 8 else {
            throw .unsupportedCompression(name: entry.name, method: entry.method)
        }
        guard entry.uncompressedSize <= limits.maxEntrySize else {
            throw .entryTooLarge(name: entry.name, size: entry.uncompressedSize)
        }
        // A stored entry's compressed size is its size, so the same cap applies to it.
        if entry.method == 0, entry.compressedSize != entry.uncompressedSize {
            throw .corrupt("stored entry sizes differ")
        }

        // The local header repeats the name and carries its own extra field; only its two
        // lengths are trusted, to find where the data starts. Sizes come from the directory.
        let local = try source.read(at: entry.localHeaderOffset, count: 30)
        guard local.u32(0) == ZipSignature.localFile else { throw .corrupt("bad local header signature") }
        let nameLength = UInt64(local.u16(26))
        let extraLength = UInt64(local.u16(28))
        let start = entry.localHeaderOffset + 30 + nameLength + extraLength
        guard entry.compressedSize <= source.count, start <= source.count - entry.compressedSize else {
            throw .truncated
        }
        // Deflate can expand stored blocks by a few bytes per 64 KB but never shrink below
        // a ratio this low for a legitimate entry; it bounds the input read as well.
        guard entry.compressedSize <= limits.maxEntrySize + limits.maxEntrySize / 8 + 1024 else {
            throw .entryTooLarge(name: entry.name, size: entry.compressedSize)
        }
        let raw = try source.read(at: start, count: Int(entry.compressedSize))

        let output: Data
        if entry.method == 0 {
            output = raw
        } else {
            output = try Inflater.inflate(raw, expectedSize: entry.uncompressedSize, name: entry.name)
        }
        guard UInt64(output.count) == entry.uncompressedSize else { throw .sizeMismatch(name: entry.name) }
        guard CRC32.checksum(output) == entry.crc32 else { throw .checksumMismatch(name: entry.name) }
        return output
    }

    /// The uncompressed bytes of the entry with this name, or nil when there is none.
    public func data(forName name: String) throws(ZipError) -> Data? {
        guard let entry = entry(named: name) else { return nil }
        return try data(for: entry)
    }

    // MARK: - Central directory

    private static func readCentralDirectory(_ source: any ZipByteSource, limits: Limits) throws(ZipError) -> [Entry] {
        let eocd = try findEndOfCentralDirectory(source)
        let record = try source.read(at: eocd, count: 22)
        var diskNumber = UInt32(record.u16(4))
        var directoryDisk = UInt32(record.u16(6))
        var entriesOnDisk = UInt64(record.u16(8))
        var entryCount = UInt64(record.u16(10))
        var directorySize = UInt64(record.u32(12))
        var directoryOffset = UInt64(record.u32(16))

        let needsZip64 = entriesOnDisk == 0xFFFF || entryCount == 0xFFFF
            || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF
        if eocd >= 20 {
            let locator = try source.read(at: eocd - 20, count: 20)
            if locator.u32(0) == ZipSignature.zip64Locator {
                let zip64Offset = locator.u64(8)
                guard zip64Offset <= source.count, source.count - zip64Offset >= 56 else { throw .truncated }
                let z = try source.read(at: zip64Offset, count: 56)
                guard z.u32(0) == ZipSignature.zip64EndOfDirectory else { throw .corrupt("bad ZIP64 end record") }
                diskNumber = z.u32(16)
                directoryDisk = z.u32(20)
                entriesOnDisk = z.u64(24)
                entryCount = z.u64(32)
                directorySize = z.u64(40)
                directoryOffset = z.u64(48)
            } else if needsZip64 {
                throw .corrupt("ZIP64 values without a ZIP64 locator")
            }
        } else if needsZip64 {
            throw .truncated
        }

        guard diskNumber == 0, directoryDisk == 0, entriesOnDisk == entryCount else { throw .multiDiskArchive }
        guard entryCount <= limits.maxEntryCount else { throw .tooManyEntries(entryCount) }
        guard directorySize <= limits.maxCentralDirectorySize else { throw .centralDirectoryTooLarge(directorySize) }
        // Each directory record is at least 46 bytes, so a count the directory cannot hold is a lie.
        guard entryCount.multipliedReportingOverflow(by: 46).partialValue <= directorySize,
              entryCount <= UInt64.max / 46
        else { throw .corrupt("entry count larger than the directory can hold") }
        guard directoryOffset <= source.count, directorySize <= source.count - directoryOffset else { throw .truncated }

        let directory = try source.read(at: directoryOffset, count: Int(directorySize))
        var entries: [Entry] = []
        entries.reserveCapacity(Int(entryCount))
        var cursor = 0
        for _ in 0..<entryCount {
            guard directory.count - cursor >= 46 else { throw .truncated }
            guard directory.u32(cursor) == ZipSignature.centralFile else { throw .corrupt("bad directory record signature") }
            let flags = directory.u16(cursor + 8)
            let method = directory.u16(cursor + 10)
            let crc = directory.u32(cursor + 16)
            var compressed = UInt64(directory.u32(cursor + 20))
            var uncompressed = UInt64(directory.u32(cursor + 24))
            let nameLength = Int(directory.u16(cursor + 28))
            let extraLength = Int(directory.u16(cursor + 30))
            let commentLength = Int(directory.u16(cursor + 32))
            var startDisk = UInt32(directory.u16(cursor + 34))
            var localOffset = UInt64(directory.u32(cursor + 42))

            let nameStart = cursor + 46
            let extraStart = nameStart + nameLength
            let recordEnd = extraStart + extraLength + commentLength
            guard recordEnd <= directory.count else { throw .truncated }

            let nameBytes = directory.bytes(nameStart, nameLength)
            let extra = directory.bytes(extraStart, extraLength)
            try readZip64Extra(
                extra, uncompressed: &uncompressed, compressed: &compressed, offset: &localOffset, disk: &startDisk
            )
            guard startDisk == 0 else { throw .multiDiskArchive }

            let rawName = ZipName.decode(nameBytes, utf8: flags & 0x0800 != 0)
            let isDirectory = rawName.hasSuffix("/") || rawName.hasSuffix("\\")
            let name = ZipName.normalise(rawName)
            cursor = recordEnd

            guard !isDirectory, !name.isEmpty else { continue }
            guard localOffset <= source.count else { throw .truncated }
            entries.append(Entry(
                name: name, compressedSize: compressed, uncompressedSize: uncompressed, method: method,
                crc32: crc, isEncrypted: flags & 0x0001 != 0, localHeaderOffset: localOffset
            ))
        }
        return entries
    }

    /// Fills in the values a ZIP64 extra field (tag 0x0001) carries. Per APPNOTE 4.5.3 it
    /// holds only the fields whose 32-bit (or 16-bit) slot is saturated, in this order.
    private static func readZip64Extra(
        _ extra: Data, uncompressed: inout UInt64, compressed: inout UInt64, offset: inout UInt64, disk: inout UInt32
    ) throws(ZipError) {
        var i = 0
        while extra.count - i >= 4 {
            let tag = extra.u16(i)
            let size = Int(extra.u16(i + 2))
            let body = i + 4
            guard extra.count - body >= size else { return } // tolerate a junk trailing extra
            if tag == 0x0001 {
                var p = body
                let end = body + size
                func next() throws(ZipError) -> UInt64 {
                    guard end - p >= 8 else { throw .corrupt("short ZIP64 extra field") }
                    defer { p += 8 }
                    return extra.u64(p)
                }
                if uncompressed == 0xFFFF_FFFF { uncompressed = try next() }
                if compressed == 0xFFFF_FFFF { compressed = try next() }
                if offset == 0xFFFF_FFFF { offset = try next() }
                if disk == 0xFFFF, end - p >= 4 { disk = extra.u32(p) }
                return
            }
            i = body + size
        }
    }

    /// The end of central directory record sits in the last 22 bytes plus up to a 64 KB
    /// comment. Scan backwards for its signature and accept the first whose comment length
    /// reaches exactly to the end of the file, so a signature inside the comment is skipped.
    private static func findEndOfCentralDirectory(_ source: any ZipByteSource) throws(ZipError) -> UInt64 {
        guard source.count >= 22 else { throw .notAZipArchive }
        let window = min(source.count, 22 + 0xFFFF)
        let tailStart = source.count - window
        let tail = try source.read(at: tailStart, count: Int(window))
        var i = tail.count - 22
        var loose: Int?
        while i >= 0 {
            if tail.u32(i) == ZipSignature.endOfDirectory {
                let commentLength = Int(tail.u16(i + 20))
                if i + 22 + commentLength == tail.count { return tailStart + UInt64(i) }
                if loose == nil { loose = i }
            }
            i -= 1
        }
        // Some writers get the comment length wrong; the last signature found is the best guess.
        if let loose { return tailStart + UInt64(loose) }
        throw .notAZipArchive
    }
}

// MARK: - Byte sources

/// Random access to the archive's bytes. Implementations are safe to read concurrently.
protocol ZipByteSource: Sendable {
    var count: UInt64 { get }
    /// Exactly `count` bytes at `offset`, or `.truncated` when they are not all there.
    func read(at offset: UInt64, count: Int) throws(ZipError) -> Data
}

struct ZipDataSource: ZipByteSource {
    let data: Data
    init(_ data: Data) { self.data = data }
    var count: UInt64 { UInt64(data.count) }

    func read(at offset: UInt64, count: Int) throws(ZipError) -> Data {
        guard count >= 0, offset <= self.count, UInt64(count) <= self.count - offset else { throw .truncated }
        let start = data.startIndex + Int(offset)
        // Copy into a fresh, zero-based Data so every caller can index from 0.
        return Data(data[start..<(start + count)])
    }
}

/// Reads with `pread`, which takes its own offset and so is safe to call from any thread.
final class ZipFileSource: ZipByteSource, @unchecked Sendable {
    // @unchecked: the only state is an immutable descriptor and size; pread is thread safe.
    private let descriptor: Int32
    let count: UInt64

    init(url: URL) throws(ZipError) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw .unreadable(String(cString: strerror(errno))) }
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            let reason = String(cString: strerror(errno))
            close(fd)
            throw .unreadable(reason)
        }
        descriptor = fd
        count = UInt64(max(0, info.st_size))
    }

    deinit { close(descriptor) }

    func read(at offset: UInt64, count: Int) throws(ZipError) -> Data {
        guard count >= 0, offset <= self.count, UInt64(count) <= self.count - offset else { throw .truncated }
        var buffer = Data(count: count)
        var done = 0
        let fd = descriptor
        let failed: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return count != 0 }
            while done < count {
                let n = pread(fd, base + done, count - done, off_t(offset) + off_t(done))
                if n < 0, errno == EINTR { continue }
                if n <= 0 { return true }
                done += n
            }
            return false
        }
        if failed { throw .truncated }
        return buffer
    }
}

// MARK: - Inflate

enum Inflater {
    /// Raw DEFLATE (RFC 1951), which is what Compression calls `COMPRESSION_ZLIB`.
    /// Output is capped at `expectedSize`: one byte more is a size mismatch, so a deflate
    /// bomb behind a small declared size stops at that size.
    static func inflate(_ input: Data, expectedSize: UInt64, name: String) throws(ZipError) -> Data {
        guard expectedSize > 0 else {
            return Data()
        }
        let capacity = Int(expectedSize)
        var output = Data(count: capacity + 1) // one spare byte detects overrun
        let result: Int? = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int? in
            output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int? in
                guard let dstBase = dst.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
                var stream = compression_stream(
                    dst_ptr: dstBase, dst_size: 0, src_ptr: dstBase, src_size: 0, state: nil
                )
                guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                    == COMPRESSION_STATUS_OK
                else { return nil }
                defer { compression_stream_destroy(&stream) }

                let empty: [UInt8] = [0]
                return empty.withUnsafeBufferPointer { emptyBuffer -> Int? in
                    if let srcBase = src.baseAddress?.assumingMemoryBound(to: UInt8.self), src.count > 0 {
                        stream.src_ptr = srcBase
                        stream.src_size = src.count
                    } else if let e = emptyBuffer.baseAddress {
                        stream.src_ptr = e
                        stream.src_size = 0
                    }
                    stream.dst_ptr = dstBase
                    stream.dst_size = dst.count
                    // FINALIZE: all input is present. Loop only while progress is made.
                    while true {
                        let before = (stream.src_size, stream.dst_size)
                        let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                        switch status {
                        case COMPRESSION_STATUS_END:
                            return dst.count - stream.dst_size
                        case COMPRESSION_STATUS_OK:
                            if stream.dst_size == 0 { return dst.count } // filled: overrun
                            if (stream.src_size, stream.dst_size) == before { return nil } // stuck
                        default:
                            return nil
                        }
                    }
                }
            }
        }
        guard let produced = result else { throw .corrupt("invalid deflate data in \(name)") }
        guard produced == capacity else { throw .sizeMismatch(name: name) }
        output.removeLast()
        return output
    }
}

// MARK: - CRC-32

enum CRC32 {
    /// IEEE 802.3 polynomial, reflected, as ZIP uses.
    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        table.withUnsafeBufferPointer { t in
            data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                for byte in bytes {
                    crc = t[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
                }
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

// MARK: - Names

enum ZipName {
    /// CP437 code points for bytes 0x80 to 0xFF, the encoding ZIP names use when flag bit 11
    /// is clear (APPNOTE appendix D).
    private static let cp437High: [Character] = Array(
        "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u{00A0}"
    )

    static func decode(_ bytes: Data, utf8: Bool) -> String {
        // Many writers (Info-ZIP included) store UTF-8 without setting the flag, so valid
        // UTF-8 wins whenever the bytes are not plain ASCII; CP437 is the fallback.
        if let text = String(bytes: bytes, encoding: .utf8), utf8 || bytes.contains(where: { $0 >= 0x80 }) {
            return text
        }
        var text = ""
        text.reserveCapacity(bytes.count)
        for byte in bytes {
            if byte < 0x80 {
                text.unicodeScalars.append(Unicode.Scalar(byte))
            } else {
                text.append(cp437High[Int(byte - 0x80)])
            }
        }
        return text
    }

    /// Forward slashes, no leading slash, no empty, "." or ".." segments, NFC.
    static func normalise(_ name: String) -> String {
        let unified = name.replacingOccurrences(of: "\\", with: "/")
        let parts = unified.split(separator: "/", omittingEmptySubsequences: true)
            .filter { $0 != "." && $0 != ".." }
        return parts.joined(separator: "/").precomposedStringWithCanonicalMapping
    }
}

enum ZipSignature {
    static let localFile: UInt32 = 0x0403_4B50
    static let centralFile: UInt32 = 0x0201_4B50
    static let endOfDirectory: UInt32 = 0x0605_4B50
    static let zip64EndOfDirectory: UInt32 = 0x0606_4B50
    static let zip64Locator: UInt32 = 0x0706_4B50
}

// MARK: - Little-endian reads

extension Data {
    /// Callers bounds-check before reading; these index from `startIndex`.
    @inline(__always) fileprivate func byte(_ i: Int) -> UInt64 { UInt64(self[startIndex + i]) }
    fileprivate func u16(_ i: Int) -> UInt16 { UInt16(byte(i) | byte(i + 1) << 8) }
    fileprivate func u32(_ i: Int) -> UInt32 {
        UInt32(byte(i) | byte(i + 1) << 8 | byte(i + 2) << 16 | byte(i + 3) << 24)
    }
    fileprivate func u64(_ i: Int) -> UInt64 { UInt64(u32(i)) | UInt64(u32(i + 4)) << 32 }
    fileprivate func bytes(_ start: Int, _ count: Int) -> Data {
        Data(self[(startIndex + start)..<(startIndex + start + count)])
    }
}

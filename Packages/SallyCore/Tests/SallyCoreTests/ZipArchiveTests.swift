import Foundation
import Testing
@testable import SallyCore

@Suite("ZIP archive")
struct ZipArchiveTests {
    static let sampleZip = "takeout-20261215T010203Z-001.zip"

    // MARK: - Archives written by real tools

    @Test func `reads an archive written by Info-ZIP and matches the loose files byte for byte`() throws {
        let archive = try ZipArchive(data: fixtureData(Self.sampleZip))
        #expect(archive.entries.count == 15) // 24 records, 9 of them directories
        #expect(!archive.entries.contains { $0.name.hasSuffix("/") })
        for entry in archive.entries {
            let loose = try fixtureData("Takeout/" + entry.name)
            #expect(try archive.data(for: entry) == loose, "\(entry.name)")
        }
        let csv = try #require(archive.entry(named: "Takeout/Saved/Want to go.csv"))
        #expect(csv.method == 8)
        #expect(csv.fileName == "Want to go.csv")
    }

    @Test func `reads from disk the same as from memory`() throws {
        let url = try fixtureURL(Self.sampleZip)
        let fromDisk = try ZipArchive(url: url)
        let fromMemory = try ZipArchive(data: Data(contentsOf: url))
        #expect(fromDisk.entries == fromMemory.entries)
        for entry in fromDisk.entries {
            #expect(try fromDisk.data(for: entry) == fromMemory.data(for: entry))
        }
    }

    @Test func `reads a ZIP64 archive and normalises non-ASCII names to NFC`() throws {
        let archive = try ZipArchive(data: fixtureData("takeout-localised-zip64.zip"))
        let names = Set(archive.entries.map(\.name))
        #expect(names.contains("Takeout/Gespeichert/Möchte ich hin.csv".precomposedStringWithCanonicalMapping))
        let data = try #require(try archive.data(forName: "Takeout/Gespeichert/Mo\u{0308}chte ich hin.csv"))
        #expect(String(decoding: data, as: UTF8.self).hasPrefix("Titel,Notiz,URL"))
    }

    @Test func `a missing file is unreadable, not a crash`() {
        #expect(throws: ZipError.self) {
            try ZipArchive(url: URL(fileURLWithPath: "/nonexistent/takeout.zip"))
        }
    }

    // MARK: - Built in memory

    @Test func `stored, deflated, empty and data-descriptor entries round trip`() throws {
        let big = String(repeating: "Cathedral Cove,,https://www.google.com/maps/place/Cathedral+Cove\n", count: 2000)
        var described = TestZip.File("described.csv", big)
        described.dataDescriptor = true
        let zip = TestZip.build([
            TestZip.File("stored.txt", "kia ora", deflate: false),
            TestZip.File("deflated.csv", big),
            TestZip.File("empty.json", ""),
            described,
        ])
        let archive = try ZipArchive(data: zip)
        #expect(archive.entries.map(\.name) == ["stored.txt", "deflated.csv", "empty.json", "described.csv"])
        #expect(archive.entries.map(\.method) == [0, 8, 0, 8])
        #expect(try archive.data(forName: "stored.txt") == Data("kia ora".utf8))
        #expect(try archive.data(forName: "deflated.csv") == Data(big.utf8))
        #expect(try archive.data(forName: "empty.json") == Data())
        #expect(try archive.data(forName: "described.csv") == Data(big.utf8))
        #expect(try archive.data(forName: "missing.csv") == nil)
    }

    @Test func `ZIP64 extra fields and end records are honoured`() throws {
        var file = TestZip.File("Takeout/Saved/Want to go.csv", "Title,Note,URL,Tags,Comment\n")
        file.zip64 = true
        let archive = try ZipArchive(data: TestZip.build([file, TestZip.File("b.txt", "b")], zip64Directory: true))
        #expect(archive.entries.count == 2)
        #expect(archive.entries[0].uncompressedSize == 28)
        #expect(try archive.data(for: archive.entries[0]) == Data("Title,Note,URL,Tags,Comment\n".utf8))
    }

    @Test(arguments: [
        // (name bytes, UTF-8 flag, expected normalised name)
        (Array("Takeout/Saved/Want to go.csv".utf8), true, "Takeout/Saved/Want to go.csv"),
        ([0x43, 0x61, 0x66, 0x82, 0x2E, 0x63, 0x73, 0x76], false, "Café.csv"), // CP437 0x82 is é
        ([0x84, 0x94, 0x81], false, "äöü"),
        (Array("Taupō.csv".utf8), false, "Taupō.csv"), // UTF-8 without the flag, as Info-ZIP writes
        (Array("../../etc/passwd".utf8), true, "etc/passwd"),
        (Array("/absolute/./path.csv".utf8), true, "absolute/path.csv"),
        (Array("windows\\style\\path.csv".utf8), true, "windows/style/path.csv"),
        (Array("Taupo\u{0304}.csv".utf8), true, "Taupō.csv"), // NFD to NFC
    ])
    func `names are decoded and normalised`(bytes: [UInt8], utf8: Bool, expected: String) throws {
        var file = TestZip.File("x", "data")
        file.rawName = bytes
        file.utf8Flag = utf8
        let archive = try ZipArchive(data: TestZip.build([file]))
        #expect(archive.entries.first?.name == expected)
    }

    @Test func `a corrupted byte fails the checksum`() throws {
        var zip = TestZip.build([TestZip.File("a.txt", "Cathedral Cove", deflate: false)])
        zip[30 + 5 + 3] ^= 0x20 // inside the stored data, after the 30-byte header and 5-byte name
        let archive = try ZipArchive(data: zip)
        #expect(throws: ZipError.checksumMismatch(name: "a.txt")) { try archive.data(for: archive.entries[0]) }
    }

    @Test func `a deflate bomb stops at the declared size`() throws {
        // 16 MB of zeros deflates to a few KB; the directory claims 1 KB.
        var bomb = TestZip.File("bomb.csv", data: Data(count: 16 << 20))
        bomb.declaredSize = 1024
        let archive = try ZipArchive(data: TestZip.build([bomb]))
        #expect(archive.entries[0].compressedSize < 100_000)
        #expect(throws: ZipError.sizeMismatch(name: "bomb.csv")) { try archive.data(for: archive.entries[0]) }
    }

    @Test func `a declared size that is too small or too large is a size mismatch`() throws {
        for declared in [UInt64(3), 5000] {
            var file = TestZip.File("a.csv", String(repeating: "x", count: 1000))
            file.declaredSize = declared
            let archive = try ZipArchive(data: TestZip.build([file]))
            #expect(throws: ZipError.sizeMismatch(name: "a.csv")) { try archive.data(for: archive.entries[0]) }
        }
    }

    @Test func `entries over the size limit are refused before reading`() throws {
        var huge = TestZip.File("huge.csv", "tiny")
        huge.declaredSize = 5 << 30 // claims 5 GB, through a ZIP64 extra field
        huge.zip64 = true
        let archive = try ZipArchive(data: TestZip.build([huge]))
        #expect(throws: ZipError.entryTooLarge(name: "huge.csv", size: 5 << 30)) { try archive.data(for: archive.entries[0]) }

        let limits = ZipArchive.Limits(maxEntrySize: 10, maxCentralDirectorySize: 1 << 20, maxEntryCount: 10)
        let small = try ZipArchive(data: TestZip.build([TestZip.File("a.txt", "eleven char")]), limits: limits)
        #expect(throws: ZipError.entryTooLarge(name: "a.txt", size: 11)) { try small.data(for: small.entries[0]) }
    }

    @Test func `encrypted and unknown-method entries are refused`() throws {
        var locked = TestZip.File("locked.csv", "secret", deflate: false)
        locked.encrypted = true
        var bzip = TestZip.File("bzip.csv", "data", deflate: false)
        bzip.method = 12
        let archive = try ZipArchive(data: TestZip.build([locked, bzip]))
        #expect(archive.entries[0].isEncrypted)
        #expect(throws: ZipError.encryptedEntry(name: "locked.csv")) { try archive.data(for: archive.entries[0]) }
        #expect(throws: ZipError.unsupportedCompression(name: "bzip.csv", method: 12)) { try archive.data(for: archive.entries[1]) }
    }

    @Test func `the end record is found behind a comment, even one containing its signature`() throws {
        let trap: [UInt8] = Array("note PK".utf8) + [0x05, 0x06] + Array(" more".utf8)
        let archive = try ZipArchive(data: TestZip.build([TestZip.File("a.txt", "a")], comment: trap))
        #expect(archive.entries.map(\.name) == ["a.txt"])
    }

    @Test(arguments: [Data(), Data("PK".utf8), Data(repeating: 0x41, count: 21), Data(repeating: 0, count: 5000)])
    func `data that is not a zip says so`(data: Data) {
        #expect(throws: ZipError.notAZipArchive) { try ZipArchive(data: data) }
    }

    @Test func `absurd central directories are refused`() throws {
        let three = TestZip.build([TestZip.File("a", "a"), TestZip.File("b", "b"), TestZip.File("c", "c")])
        let few = ZipArchive.Limits(maxEntrySize: 1 << 20, maxCentralDirectorySize: 1 << 20, maxEntryCount: 2)
        #expect(throws: ZipError.tooManyEntries(3)) { try ZipArchive(data: three, limits: few) }
        let tiny = ZipArchive.Limits(maxEntrySize: 1 << 20, maxCentralDirectorySize: 10, maxEntryCount: 100)
        #expect(throws: ZipError.centralDirectoryTooLarge(141)) { try ZipArchive(data: three, limits: tiny) }

        // An entry count the directory cannot hold: rewrite both counts in the end record.
        var lying = three
        let end = lying.count - 22
        lying[end + 8] = 0xFF; lying[end + 9] = 0x00; lying[end + 10] = 0xFF; lying[end + 11] = 0x00
        #expect(throws: ZipError.corrupt("entry count larger than the directory can hold")) { try ZipArchive(data: lying) }

        #expect(throws: ZipError.multiDiskArchive) { try ZipArchive(data: TestZip.build([TestZip.File("a", "a")], disk: 1)) }
    }

    // MARK: - Fuzzing

    /// Every outcome must be a value or a ZipError: never a crash, a hang or a runaway allocation.
    private func exercise(_ data: Data) {
        guard let archive = try? ZipArchive(data: data) else { return }
        for entry in archive.entries {
            if let bytes = try? archive.data(for: entry) {
                #expect(UInt64(bytes.count) == entry.uncompressedSize)
                #expect(CRC32.checksum(bytes) == entry.crc32)
            }
        }
    }

    @Test func `every truncation of a real archive fails cleanly`() throws {
        let zip = try fixtureData(Self.sampleZip)
        for length in 0..<zip.count { exercise(zip.prefix(length)) }
        // Truncation from the front shifts every offset.
        for start in stride(from: 1, to: zip.count, by: 7) { exercise(zip.suffix(from: start)) }
    }

    @Test(arguments: [UInt64(1), 2, 3, 4])
    func `random bit flips and byte stomps never crash`(seed: UInt64) throws {
        var rng = SplitMix64(seed: seed)
        let real = try fixtureData(Self.sampleZip)
        var file64 = TestZip.File("Saved/Want to go.csv", String(repeating: "Hot Water Beach,,https://maps.google.com\n", count: 50))
        file64.zip64 = true
        var described = TestZip.File("d.json", "{\"type\":\"FeatureCollection\",\"features\":[]}")
        described.dataDescriptor = true
        let built = TestZip.build([file64, described, TestZip.File("s.txt", "stored", deflate: false)], zip64Directory: true)
        for original in [real, built] {
            for _ in 0..<600 {
                var data = original
                for _ in 0..<Int.random(in: 1...6, using: &rng) {
                    let i = Int.random(in: 0..<data.count, using: &rng)
                    if Bool.random(using: &rng) {
                        data[i] ^= UInt8(1) << UInt8.random(in: 0..<8, using: &rng)
                    } else {
                        data[i] = [0x00, 0xFF, 0x7F, 0x80].randomElement(using: &rng) ?? 0
                    }
                }
                exercise(data)
            }
        }
    }

    @Test func `a truncated file on disk fails cleanly`() throws {
        let zip = try fixtureData(Self.sampleZip)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sally-truncated-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: url) }
        for length in [0, 10, zip.count / 2, zip.count - 30, zip.count - 1] {
            try zip.prefix(length).write(to: url)
            if let archive = try? ZipArchive(url: url) {
                for entry in archive.entries { _ = try? archive.data(for: entry) }
            }
        }
    }
}

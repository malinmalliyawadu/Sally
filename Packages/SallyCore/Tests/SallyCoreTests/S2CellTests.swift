import Foundation
import Testing
@testable import SallyCore

@Suite("S2 cells")
struct S2CellTests {
    /// Leaf cell ids and their centres, from the reference decoder the orchestrator verified
    /// against real Google feature ids (Python, in the report), with ids made by an
    /// independent encoder. Covers all six faces, both poles, face edges and both sides of
    /// the antimeridian. Bangkok's id starts 0x30e2 and Wellington's 0x6d38, the same
    /// prefixes real Google feature ids for those cities carry.
    static let vectors: [(String, UInt64, Int, Double, Double)] = [
        ("Wellington", 0x6d38afd44bc8ee23, 3, -41.286500028411815, 174.77620000402786),
        ("Taupō", 0x6d6bf0c6dcaf4bd3, 3, -38.68569996676083, 176.07020001203693),
        ("Martinborough", 0x6d472d1338f67ba3, 3, -41.21799997378186, 175.4589999628217),
        ("Bangkok", 0x30e2991483f02417, 1, 13.756300000144352, 100.50180000904639),
        ("Greenwich", 0x487602818b57b5df, 2, 51.47789998266307, -0.0015000364450749072),
        ("Quito", 0x91d5907c4b914e6d, 4, -0.18070000226128524, -78.46779996580074),
        ("Null Island", 0x1000000000445545, 0, 9.999836921163184e-05, 9.999836921178413e-05),
        ("North Pole area", 0x45555638c9acb30d, 2, 89.89999998863591, 9.99999434953534),
        ("South Pole area", 0xa55556911ed90f8b, 5, -89.90000001652402, -150.0000057178632),
        ("Antimeridian east", 0x6e200077fda4df6f, 3, -16.49999997694723, 179.9999000016308),
        ("Antimeridian west", 0x71dfff88025b2091, 3, -16.49999997694723, -179.9999000016308),
        ("Face 0/1 edge", 0x3d8820aa0711aac5, 1, 9.999999982663335, 45.000099998347395),
        ("Face 1/2 edge", 0x378081d8009d5fff, 1, 35.26999999017848, 90.0000000355739),
        ("Face 3", 0x7182f8d7d6ae4abd, 3, -19.99999997925157, -169.99999998480416),
        ("Face 4", 0x854001a06290bf5f, 4, 4.999999966170769, -95.00000003568951),
        ("Face 2", 0x5c6ce6571e767c59, 2, 60.00000000939337, 120.00000004266889),
        ("Honolulu", 0x7c006e754a2c74d3, 3, 21.306900029644957, -157.85830000514264),
        ("Cape Horn", 0xbc4f6a296080044b, 5, -55.980000023012785, -67.2700000088853),
    ]

    @Test(arguments: vectors)
    func `leaf cells decode to the reference centre`(vector: (String, UInt64, Int, Double, Double)) throws {
        let (name, id, face, lat, lon) = vector
        let cell = try #require(S2Cell(id: id), "\(name)")
        #expect(cell.face == face)
        #expect(cell.level == 30)
        #expect(abs(cell.center.lat - lat) < 1e-9, "\(name)")
        #expect(abs(cell.center.lon - lon) < 1e-9, "\(name)")
    }

    @Test func `all six faces are covered by the vectors`() {
        #expect(Set(Self.vectors.map(\.2)) == [0, 1, 2, 3, 4, 5])
    }

    @Test func `random points round trip through an independent encoder`() {
        var rng = SplitMix64(seed: 30)
        for _ in 0..<5000 {
            let lat = Double.random(in: -89.999...89.999, using: &rng)
            let lon = Double.random(in: -180...180, using: &rng)
            guard let cell = S2Cell(id: s2LeafID(lat: lat, lon: lon)) else {
                Issue.record("encoder produced an invalid id for \(lat), \(lon)")
                continue
            }
            let back = cell.center
            #expect(Geo.distance(Coordinate(lat: lat, lon: lon), back) < 0.05, "\(lat), \(lon)")
        }
    }

    @Test(arguments: [
        (UInt64(0), "zero"),
        (UInt64(0xC000_0000_0000_0001), "face 6"),
        (UInt64(0xE000_0000_0000_0001), "face 7"),
        (UInt64(0x6d38_afd4_4bc8_ee22), "level marker at an odd bit"),
    ])
    func `malformed ids are rejected`(id: UInt64, why: String) {
        #expect(S2Cell(id: id) == nil, "\(why)")
    }

    @Test(arguments: [
        ("0x6d38afd44bc8ee23", true), ("6d38afd44bc8ee23", true), ("0X6D38AFD44BC8EE23", true),
        ("0x", false), ("", false), ("0xZZ", false), ("0x16d38afd44bc8ee23", false), ("0x0", false),
    ])
    func `hex parsing`(text: String, valid: Bool) {
        #expect((S2Cell(hex: text) != nil) == valid, "\(text)")
    }

    @Test(arguments: [8, 12, 16, 20, 24])
    func `a coarser cell decodes to its true centre, within its own size of any point in it`(level: Int) throws {
        let leaf: UInt64 = 0x6d38afd44bc8ee23 // Wellington
        let lsb = UInt64(1) << UInt64(2 * (30 - level))
        let parentID = (leaf & ~(2 * lsb - 1)) | lsb
        let parent = try #require(S2Cell(id: parentID))
        #expect(parent.level == level)
        let distance = Geo.distance(parent.center, Coordinate(lat: -41.2865, lon: 174.7762))
        #expect(distance < parent.approximateSizeMeters)
        // The centre is itself inside the parent: its leaf id falls in the parent's range.
        let centreLeaf = s2LeafID(lat: parent.center.lat, lon: parent.center.lon)
        #expect(centreLeaf >= parentID - (lsb - 1) && centreLeaf <= parentID + (lsb - 1))
    }

    @Test func `sizes shrink by half per level`() throws {
        let face = try #require(S2Cell(id: 0x7000_0000_0000_0000)) // face 3, level 0
        #expect(face.level == 0)
        #expect(abs(face.approximateSizeMeters - 10_007_543) < 1)
        let leaf = try #require(S2Cell(id: 0x6d38afd44bc8ee23))
        #expect(leaf.approximateSizeMeters < 0.01)
    }
}

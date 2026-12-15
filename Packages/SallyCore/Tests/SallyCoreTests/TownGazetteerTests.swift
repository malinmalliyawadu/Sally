import Foundation
import Testing
@testable import SallyCore

private func town(_ name: String, _ lat: Double, _ lon: Double, _ rank: String, _ population: Int? = nil) -> Town {
    Town(id: "t:\(name)", name: name, lat: lat, lon: lon, rank: rank, population: population)
}

/// A point `km` kilometres north of a coordinate.
private func north(of c: (Double, Double), _ km: Double) -> (Double, Double) { (c.0 + km / 111.195, c.1) }

@Suite("Town gazetteer")
struct TownGazetteerTests {
    static let taupo = (-38.6857, 176.0702)

    @Test func `a town within 15 km wins over a nearer hamlet`() throws {
        let hamlet = north(of: Self.taupo, 0.3)
        let townAt = north(of: Self.taupo, 14)
        let g = TownGazetteer(towns: [
            town("Tiny", hamlet.0, hamlet.1, "hamlet"),
            town("Taupō", townAt.0, townAt.1, "town", 26_000),
        ])
        let result = try #require(g.nearest(to: Coordinate(lat: Self.taupo.0, lon: Self.taupo.1)))
        #expect(result.town.name == "Taupō")
        #expect(abs(result.distanceMeters - 14_000) < 50)
        #expect(g.closest(to: Coordinate(lat: Self.taupo.0, lon: Self.taupo.1))?.town.name == "Tiny")
    }

    @Test func `a hamlet is named when no town is within reach`() throws {
        let hamlet = north(of: Self.taupo, 0.3)
        let townAt = north(of: Self.taupo, 16)
        let g = TownGazetteer(towns: [
            town("Tiny", hamlet.0, hamlet.1, "hamlet"),
            town("Far Town", townAt.0, townAt.1, "town"),
        ])
        #expect(g.nearest(to: Coordinate(lat: Self.taupo.0, lon: Self.taupo.1))?.town.name == "Tiny")
    }

    @Test(arguments: [
        // (rank of the place 1 km away, km to a town, expected winner). The near place
        // scores 1 km plus its handicap: village 6, suburb 9, locality 16.
        ("village", 5.5, "Big"), ("village", 6.5, "Near"),
        ("suburb", 8.5, "Big"), ("suburb", 9.5, "Near"),
        ("locality", 15.5, "Big"), ("locality", 16.5, "Near"),
        ("city", 0.5, "Big"), ("city", 1.5, "Near"),
    ] as [(String, Double, String)])
    func `size handicaps`(rank: String, townKm: Double, winner: String) {
        let near = north(of: Self.taupo, 1)
        let big = north(of: Self.taupo, townKm)
        let g = TownGazetteer(towns: [
            town("Near", near.0, near.1, rank),
            town("Big", big.0, big.1, "town"),
        ])
        #expect(g.nearest(to: Coordinate(lat: Self.taupo.0, lon: Self.taupo.1))?.town.name == winner)
    }

    @Test func `nearest matches a brute-force scan of the naming rule`() {
        var rng = SplitMix64(seed: 0x70E5)
        let ranks = ["city", "town", "village", "suburb", "hamlet", "locality", "isolated_dwelling"]
        var towns: [Town] = []
        for i in 0..<3_000 {
            towns.append(town("T\(i)", Double.random(in: -47 ... -34.5, using: &rng), Double.random(in: 166.5 ... 178.5, using: &rng),
                              ranks[Int.random(in: 0..<ranks.count, using: &rng)]))
        }
        let g = TownGazetteer(towns: towns)
        for _ in 0..<300 {
            let o = Coordinate(lat: Double.random(in: -47.5 ... -34, using: &rng), lon: Double.random(in: 166 ... 179, using: &rng))
            var best: (Double, Int)?
            for (i, t) in towns.enumerated() {
                let score = Geo.distance(o, t.coordinate) + t.townRank.namingHandicapMeters
                if best == nil || score < (best?.0 ?? .infinity) { best = (score, i) }
            }
            #expect(g.nearest(to: o)?.town.id == best.map { towns[$0.1].id })
        }
    }

    @Test func `a town is known by its exact name, macrons and case aside`() {
        #expect(Self.searchable.hasTown(named: "Taupō"))
        #expect(Self.searchable.hasTown(named: "TAUPO"))
        #expect(Self.searchable.hasTown(named: "otaki beach"))
        #expect(!Self.searchable.hasTown(named: "Taup"))
        #expect(!Self.searchable.hasTown(named: "Lake Taupō"))
        #expect(!TownGazetteer.empty.hasTown(named: "Taupō"))
    }

    @Test func `empty gazetteer`() {
        #expect(TownGazetteer.empty.nearest(to: Coordinate(lat: -41, lon: 174)) == nil)
        #expect(TownGazetteer.empty.search("a").isEmpty)
    }

    static let searchable = TownGazetteer(towns: [
        town("Taupō", -38.6857, 176.0702, "town", 26_000),
        town("Whangārei", -35.7251, 174.3237, "city", 55_000),
        town("Mount Maunganui", -37.6420, 176.1860, "suburb", 20_000),
        town("Maungatapere", -35.75, 174.20, "village", 500),
        town("Auckland", -36.8485, 174.7633, "city", 1_700_000),
        town("Taupaki", -36.81, 174.55, "locality"),
        town("Ōtaki", -40.7570, 175.1500, "town", 6_000),
        town("Ōtaki Beach", -40.75, 175.12, "village", 1_500),
        town("Wānaka", -44.7032, 169.1321, "town", 13_000),
        town("Te Kūiti", -38.3333, 175.1667, "town", 4_600),
        town("Kaitaia", -35.1167, 173.2667, "town", 5_900),
    ])

    @Test(arguments: [
        ("taupo", ["Taupō"]),
        ("TAUPŌ", ["Taupō"]),
        ("whangarei", ["Whangārei"]),
        ("whangārei", ["Whangārei"]),
        ("otaki", ["Ōtaki", "Ōtaki Beach"]),
        ("kuiti", ["Te Kūiti"]),
        ("maunga", ["Maungatapere", "Mount Maunganui"]),
        ("taup", ["Taupō", "Taupaki"]),
        ("ai", ["Kaitaia"]),
        ("beach", ["Ōtaki Beach"]),
        ("aup", ["Taupō", "Taupaki"]),
        ("  wanaka ", ["Wānaka"]),
        ("", []),
        ("zzz", []),
    ] as [(String, [String])])
    func `search folds case and macrons and ranks prefix matches first`(query: String, expected: [String]) {
        #expect(Self.searchable.search(query).map(\.name) == expected)
    }

    @Test func `search ranks bigger places first within a group and honours the limit`() {
        let g = TownGazetteer(towns: [
            town("Te Aroha", -37.54, 175.71, "town", 4_000),
            town("Te Anau", -45.41, 167.72, "town", 3_000),
            town("Te Awamutu", -38.01, 175.32, "town", 13_000),
            town("Te Araroa", -37.63, 178.37, "village", 300),
        ])
        #expect(g.search("te a").map(\.name) == ["Te Awamutu", "Te Aroha", "Te Anau", "Te Araroa"])
        #expect(g.search("te a", limit: 2).map(\.name) == ["Te Awamutu", "Te Aroha"])
        #expect(g.search("te a", limit: 0).isEmpty)
    }

    @Test func `smoke test on a trimmed copy of the real towns`() throws {
        // Every city and town in App/Resources/towns.json, plus everything within 30 km of
        // Taupō and Wellington.
        let g = try TownGazetteer.load(from: fixtureURL("towns_trimmed.json"))
        #expect(g.towns.count > 200)
        #expect(g.nearest(to: Coordinate(lat: -38.6857, lon: 176.0702))?.town.name.hasPrefix("Taup") == true)
        #expect(g.search("taupo").first?.name.hasPrefix("Taup") == true)
        #expect(g.search("whangarei").first.map { TownGazetteer.fold($0.name) } == "whangarei")
    }

    @Test func `town ranks parse leniently`() {
        #expect(TownRank("City") == .city)
        #expect(TownRank("neighbourhood") == .suburb)
        #expect(TownRank("isolated_dwelling") == .locality)
        #expect(TownRank("") == .other)
        #expect(TownRank.city > TownRank.village)
    }
}

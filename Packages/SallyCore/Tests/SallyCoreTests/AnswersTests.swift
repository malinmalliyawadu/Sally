import Foundation
import Testing
@testable import SallyCore

/// Taupō town centre.
private let origin = Coordinate(lat: -38.6857, lon: 176.0702)

/// A point `km` kilometres due north of the origin.
private func north(_ km: Double) -> (lat: Double, lon: Double) {
    (origin.lat + km / 111.195, origin.lon)
}

private func station(_ id: String, km: Double, tier: FuelTier?, diesel: Bool? = true) -> Place {
    let p = north(km)
    return makePlace(id, .fuel, lat: p.lat, lon: p.lon, fuel: tier.map { FuelInfo(diesel: diesel, tier: $0) })
}

@Suite("Answers")
struct AnswersTests {
    // MARK: Diesel

    @Test func `stations known to lack diesel are left out, unknown diesel is kept`() {
        let catalog = PlaceCatalog(places: [
            station("no", km: 0.5, tier: .discount, diesel: false),
            station("maybe", km: 1, tier: .discount, diesel: nil),
            station("yes", km: 2, tier: .discount, diesel: true),
        ])
        let ids = catalog.answers(for: .diesel, near: origin, profile: TravelProfile()).map(\.id)
        #expect(ids == ["maybe", "yes"])
    }

    @Test func `a discount brand outranks a dearer brand that is only a little closer`() {
        let catalog = PlaceCatalog(places: [
            station("z", km: 1, tier: .major),
            station("gas", km: 2, tier: .standard),
            station("gull", km: 4, tier: .discount),
        ])
        let hits = catalog.answers(for: .diesel, near: origin, profile: TravelProfile())
        // Effective: gull 4, gas 2 + 3 = 5, z 1 + 6 = 7.
        #expect(hits.map(\.id) == ["gull", "gas", "z"])
        // Distances stay real.
        #expect(abs(hits[0].distanceMeters - 4_000) < 20)
        #expect(abs(hits[2].distanceMeters - 1_000) < 20)
    }

    @Test func `a major next door still beats a discount station 40 km away`() {
        let catalog = PlaceCatalog(places: [
            station("gull-far", km: 40, tier: .discount),
            station("bp-next-door", km: 0.2, tier: .major),
        ])
        let ids = catalog.answers(for: .diesel, near: origin, profile: TravelProfile()).map(\.id)
        #expect(ids == ["bp-next-door", "gull-far"])
    }

    @Test(arguments: [
        // A major must be more than 6 km closer than a discount station to rank first.
        (5.9, false), (6.1, true),
    ])
    func `the major handicap is 6 km`(discountKmFurther: Double, majorFirst: Bool) {
        let catalog = PlaceCatalog(places: [
            station("major", km: 1, tier: .major),
            station("discount", km: 1 + discountKmFurther, tier: .discount),
        ])
        let first = catalog.answers(for: .diesel, near: origin, profile: TravelProfile()).first?.id
        #expect(first == (majorFirst ? "major" : "discount"))
    }

    @Test func `handicap constants and unknown tier`() {
        #expect(DieselRanking.discountHandicapMeters == 0)
        #expect(DieselRanking.standardHandicapMeters == 3_000)
        #expect(DieselRanking.majorHandicapMeters == 6_000)
        #expect(DieselRanking.handicapMeters(for: nil) == DieselRanking.standardHandicapMeters)
        #expect(DieselRanking.effectiveDistance(1_000, tier: .major) == 7_000)
        // A station with no fuel details counts as standard and is kept.
        let catalog = PlaceCatalog(places: [
            station("unknown", km: 1, tier: nil),
            station("discount", km: 3.5, tier: .discount),
        ])
        #expect(catalog.answers(for: .diesel, near: origin, profile: TravelProfile()).map(\.id) == ["discount", "unknown"])
    }

    @Test func `diesel ranking is exact against a brute-force scan`() {
        var rng = SplitMix64(seed: 0xD1E5_E100)
        var places: [Place] = []
        let tiers: [FuelTier?] = [.discount, .standard, .major, nil]
        for i in 0..<2_000 {
            let lat = Double.random(in: -41 ... -36.5, using: &rng)
            let lon = Double.random(in: 173.5 ... 178, using: &rng)
            let tier = tiers[Int.random(in: 0..<4, using: &rng)]
            let diesel: Bool? = [true, false, nil][Int.random(in: 0..<3, using: &rng)]
            places.append(makePlace("f\(i)", .fuel, lat: lat, lon: lon, fuel: tier.map { FuelInfo(diesel: diesel, tier: $0) }))
        }
        let catalog = PlaceCatalog(places: places)
        for q in 0..<150 {
            let o = Coordinate(lat: Double.random(in: -41.5 ... -36, using: &rng), lon: Double.random(in: 173 ... 178.5, using: &rng))
            let within: Double? = [nil, 10_000, 30_000][q % 3]
            let limit = [1, 5, 20, 3_000][q % 4]
            let got = catalog.answers(for: .diesel, near: o, profile: TravelProfile(), limit: limit, within: within)
            var want: [(Double, Int, String)] = []
            for (i, p) in places.enumerated() where p.fuel?.diesel != false {
                let d = Geo.distance(o, p.coordinate)
                if let within, d > within { continue }
                want.append((d + DieselRanking.handicapMeters(for: p.fuel?.tier), i, p.id))
            }
            want.sort { ($0.0, $0.1) < ($1.0, $1.1) }
            #expect(got.map(\.id) == want.prefix(limit).map(\.2))
        }
    }

    @Test func `within limits the real distance for diesel`() {
        let catalog = PlaceCatalog(places: [
            station("gull", km: 12, tier: .discount),
            station("z", km: 8, tier: .major),
        ])
        let ids = catalog.answers(for: .diesel, near: origin, profile: TravelProfile(), within: 10_000).map(\.id)
        #expect(ids == ["z"])
    }

    // MARK: Sleep

    private func camp(_ id: String, km: Double, _ info: CampInfo?) -> Place {
        let p = north(km)
        return makePlace(id, .camp, lat: p.lat, lon: p.lon, camp: info)
    }

    @Test func `NZMCA parks only for members`() {
        let catalog = PlaceCatalog(places: [
            camp("nzmca", km: 1, CampInfo(type: .nzmca, fee: .paid)),
            camp("doc", km: 2, CampInfo(type: .doc, fee: .paid)),
        ])
        #expect(catalog.answers(for: .sleep, near: origin, profile: TravelProfile(nzmcaMember: false)).map(\.id) == ["doc"])
        #expect(catalog.answers(for: .sleep, near: origin, profile: TravelProfile(nzmcaMember: true)).map(\.id) == ["nzmca", "doc"])
    }

    @Test func `self-contained-only sites only when the van is certified`() {
        let catalog = PlaceCatalog(places: [
            camp("sc", km: 1, CampInfo(type: .freedom, fee: .free, selfContainedOnly: true)),
            camp("open", km: 2, CampInfo(type: .freedom, fee: .free, selfContainedOnly: false)),
            camp("unsure", km: 3, CampInfo(type: .freedom, fee: .free, selfContainedOnly: nil)),
            camp("bare", km: 4, nil),
        ])
        #expect(catalog.answers(for: .sleep, near: origin, profile: TravelProfile(selfContained: false)).map(\.id) == ["open", "unsure", "bare"])
        #expect(catalog.answers(for: .sleep, near: origin, profile: TravelProfile(selfContained: true)).map(\.id) == ["sc", "open", "unsure", "bare"])
    }

    @Test func `free camps outrank paid ones unless much further`() {
        let catalog = PlaceCatalog(places: [
            camp("top10", km: 1.7, CampInfo(type: .holidayPark, fee: .paid)),
            camp("reids", km: 2.7, CampInfo(type: .freedom, fee: .free)),
            camp("doc-paid", km: 1, CampInfo(type: .doc, fee: .paid)),
            camp("resort", km: 0.5, CampInfo(type: .other, fee: .unknown)),
        ])
        // Effective: reids 2.7, doc-paid 1.3 + 5 = 6.3, resort 0.65 + 7 = 7.65, top10 2.38 + 10 = 12.38.
        let hits = catalog.answers(for: .sleep, near: origin, profile: TravelProfile())
        #expect(hits.map(\.id) == ["reids", "doc-paid", "resort", "top10"])
        #expect(abs(hits[0].distanceMeters - 2_700) < 20)
        // Switched off: strictly nearest.
        let nearest = catalog.answers(for: .sleep, near: origin, profile: TravelProfile(preferFreeCamps: false))
        #expect(nearest.map(\.id) == ["resort", "doc-paid", "top10", "reids"])
    }

    /// A park 1 km away counts as 1.4 km plus 10 km: a free site leads up to 11.4 km away.
    @Test(arguments: [(10.3, false), (10.5, true)] as [(Double, Bool)])
    func `a holiday park must be much closer than a free site`(freeKmFurther: Double, parkFirst: Bool) {
        let catalog = PlaceCatalog(places: [
            camp("park", km: 1, CampInfo(type: .holidayPark, fee: .paid)),
            camp("free", km: 1 + freeKmFurther, CampInfo(type: .freedom, fee: .free)),
        ])
        #expect(catalog.answers(for: .sleep, near: origin, profile: TravelProfile()).first?.id == (parkFirst ? "park" : "free"))
    }

    @Test func `camp handicap constants`() {
        #expect(CampRanking.freeHandicapMeters == 0)
        #expect(CampRanking.lowCostHandicapMeters == 5_000)
        #expect(CampRanking.unknownFeeHandicapMeters == 7_000)
        #expect(CampRanking.paidHandicapMeters == 10_000)
        #expect(CampRanking.handicapMeters(for: nil) == 7_000)
        #expect(CampRanking.handicapMeters(for: CampInfo(type: .doc, fee: .free)) == 0)
        #expect(CampRanking.handicapMeters(for: CampInfo(type: .nzmca, fee: .paid)) == 5_000)
        #expect(CampRanking.handicapMeters(for: CampInfo(type: .other, fee: .paid)) == 10_000)
        #expect(CampRanking.distanceShare(for: CampInfo(type: .doc, fee: .free)) == 0)
        #expect(CampRanking.distanceShare(for: CampInfo(type: .doc, fee: .paid)) == 0.3)
        #expect(CampRanking.distanceShare(for: CampInfo(type: .holidayPark, fee: .paid)) == 0.4)
        #expect(CampRanking.distanceShare(for: nil) == 0.3)
        #expect(CampRanking.effectiveDistance(500, camp: CampInfo(type: .holidayPark, fee: .unknown)) == 7_650)
        #expect(CampRanking.effectiveDistance(10_000, camp: CampInfo(type: .doc, fee: .paid)) == 18_000)
    }

    @Test func `sleep ranking is exact against a brute-force scan`() {
        var rng = SplitMix64(seed: 0xCA4F)
        let types = CampType.allCases
        let fees: [Fee] = [.free, .paid, .unknown]
        var places: [Place] = []
        for i in 0..<1_500 {
            let info: CampInfo? = i % 13 == 0 ? nil : CampInfo(
                type: types[Int.random(in: 0..<types.count, using: &rng)], fee: fees[Int.random(in: 0..<3, using: &rng)],
                selfContainedOnly: [true, false, nil][Int.random(in: 0..<3, using: &rng)])
            places.append(makePlace("c\(i)", .camp, lat: Double.random(in: -41 ... -37, using: &rng),
                                    lon: Double.random(in: 174 ... 177, using: &rng), camp: info))
        }
        let catalog = PlaceCatalog(places: places)
        let profile = TravelProfile(nzmcaMember: false, selfContained: false)
        for q in 0..<100 {
            let o = Coordinate(lat: Double.random(in: -41 ... -37, using: &rng), lon: Double.random(in: 174 ... 177, using: &rng))
            let limit = [1, 10, 2_000][q % 3]
            var want: [(Double, Int, String)] = []
            for (i, p) in places.enumerated() where profile.canUse(p) {
                want.append((CampRanking.effectiveDistance(from: o, to: p, straightMeters: Geo.distance(o, p.coordinate)), i, p.id))
            }
            want.sort { ($0.0, $0.1) < ($1.0, $1.1) }
            #expect(catalog.answers(for: .sleep, near: o, profile: profile, limit: limit).map(\.id) == want.prefix(limit).map(\.2))
        }
    }

    @Test func `free beats a paid DOC site that is closer in a straight line but not much`() throws {
        // Wellington: Catchpool (paid DOC) is 14 km away but some 45 min by road round the
        // harbour; Ngatitoa Domain (free) is 22 km and 20 min on the motorway.
        let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
        let order = ShippedData.catalog.answers(for: .sleep, near: wellington, profile: TravelProfile(), limit: 8).map(\.place.name)
        let ngatitoa = try #require(order.firstIndex(of: "Ngatitoa Domain Camping"))
        #expect(ngatitoa < order.firstIndex(of: "Catchpool Camp Ground") ?? order.count)
        #expect(ShippedData.catalog.answers(for: .sleep, near: wellington, profile: TravelProfile(), limit: 1).first?.place.camp?.fee == .free)
        // Strictly nearest is untouched.
        let nearest = ShippedData.catalog.answers(for: .sleep, near: wellington, profile: TravelProfile(preferFreeCamps: false), limit: 3)
        #expect(nearest.map(\.distanceMeters) == nearest.map(\.distanceMeters).sorted())
    }

    @Test func `a camp over the Alps ranks by the road round them`() {
        // From Fox Glacier township, a camp in Aoraki Mount Cook Village is 35 km in a straight
        // line and hours by road: it never beats a West Coast camp that is a little further.
        let fox = Coordinate(lat: -43.464, lon: 170.017)
        let village = makePlace("village", .camp, lat: -43.735, lon: 170.096, camp: CampInfo(type: .doc, fee: .free))
        let coast = makePlace("coast", .camp, lat: -43.80, lon: 169.60, camp: CampInfo(type: .doc, fee: .free))
        let catalog = PlaceCatalog(places: [village, coast])
        #expect(catalog.answers(for: .sleep, near: fox, profile: TravelProfile()).map(\.id) == ["coast", "village"])
    }

    // MARK: Profile

    @Test func `a stored profile without newer keys still decodes with defaults`() throws {
        let old = Data(#"{"snapMember":false,"cityFitnessMember":true,"simplicityAccess":true,"nzmcaMember":true,"selfContained":true}"#.utf8)
        let profile = try JSONDecoder().decode(TravelProfile.self, from: old)
        #expect(profile == TravelProfile(snapMember: false, cityFitnessMember: true, simplicityAccess: true,
                                         nzmcaMember: true, selfContained: true, preferFreeCamps: true))
        #expect(try JSONDecoder().decode(TravelProfile.self, from: Data("{}".utf8)) == TravelProfile())
    }

    @Test func `profiles round-trip through JSON`() throws {
        let profile = TravelProfile(snapMember: false, simplicityAccess: true, preferFreeCamps: false)
        let data = try JSONEncoder().encode(profile)
        #expect(try JSONDecoder().decode(TravelProfile.self, from: data) == profile)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(TravelProfile.self, from: Data(#"{"snapMember":"yes"}"#.utf8)) }
    }

    // MARK: Shower

    private func gym(_ id: String, km: Double, _ chain: GymChain, simplicity: Bool? = nil) -> Place {
        let p = north(km)
        return makePlace(id, .gym, lat: p.lat, lon: p.lon, gym: GymInfo(chain: chain, access24h: true, isSimplicity: simplicity))
    }

    @Test func `shower answers follow chain memberships and Simplicity access`() {
        let catalog = PlaceCatalog(places: [
            gym("snap", km: 1, .snap),
            gym("city", km: 2, .cityFitness, simplicity: false),
            gym("simplicity", km: 3, .cityFitness, simplicity: true),
            gym("city-unknown", km: 4, .cityFitness, simplicity: nil),
            makePlace("no-gym-info", .gym, lat: north(0.5).lat, lon: origin.lon),
        ])
        func ids(_ p: TravelProfile) -> [String] { catalog.answers(for: .shower, near: origin, profile: p).map(\.id) }
        #expect(ids(TravelProfile()) == ["snap", "city", "city-unknown"])
        #expect(ids(TravelProfile(snapMember: false)) == ["city", "city-unknown"])
        #expect(ids(TravelProfile(cityFitnessMember: false)) == ["snap"])
        #expect(ids(TravelProfile(cityFitnessMember: false, simplicityAccess: true)) == ["snap", "simplicity"])
        #expect(ids(TravelProfile(simplicityAccess: true)) == ["snap", "city", "simplicity", "city-unknown"])
        #expect(ids(TravelProfile(snapMember: false, cityFitnessMember: false)).isEmpty)
    }

    // MARK: Food

    @Test func `food is supermarkets nearest first`() {
        let catalog = PlaceCatalog(places: [
            makePlace("far", .supermarket, lat: north(5).lat, lon: origin.lon),
            makePlace("near", .supermarket, lat: north(1).lat, lon: origin.lon),
            makePlace("fuel", .fuel, lat: north(0.1).lat, lon: origin.lon),
        ])
        #expect(catalog.answers(for: .food, near: origin, profile: TravelProfile()).map(\.id) == ["near", "far"])
        #expect(catalog.bestAnswer(for: .food, near: origin, profile: TravelProfile())?.id == "near")
        #expect(catalog.bestAnswer(for: .food, near: origin, profile: TravelProfile(), within: 500) == nil)
    }
}

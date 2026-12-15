import Foundation
import Testing
@testable import SallyCore

/// The reference answer: a full scan, ordered by distance then catalog order.
private func bruteForce(
    _ places: [Place], kinds: Set<PlaceKind>, origin: Coordinate, limit: Int, within: Double?,
    matching: ((Place) -> Bool)?
) -> [PlaceHit] {
    // Sort light (distance, index) pairs, not whole places: debug builds copy slowly.
    var hits: [(distance: Double, index: Int)] = []
    for (i, place) in places.enumerated() where kinds.contains(place.kind) {
        if let matching, !matching(place) { continue }
        let d = Geo.distance(origin, place.coordinate)
        if let within, d > within { continue }
        hits.append((d, i))
    }
    hits.sort { $0.distance < $1.distance || ($0.distance == $1.distance && $0.index < $1.index) }
    return hits.prefix(max(0, limit)).map { PlaceHit(place: places[$0.index], distanceMeters: $0.distance) }
}

private func randomPlaces(count: Int, rng: inout SplitMix64, latRange: ClosedRange<Double>, lonRange: ClosedRange<Double>) -> [Place] {
    let kinds = PlaceKind.allCases
    var places: [Place] = []
    places.reserveCapacity(count)
    for i in 0..<count {
        // Mostly uniform, with clusters (towns) and exact duplicates to exercise ties.
        let lat: Double, lon: Double
        switch Int.random(in: 0..<10, using: &rng) {
        case 0..<6:
            lat = Double.random(in: latRange, using: &rng)
            lon = Double.random(in: lonRange, using: &rng)
        case 6..<9 where !places.isEmpty:
            let near = places[Int.random(in: 0..<places.count, using: &rng)]
            lat = near.lat + Double.random(in: -0.02...0.02, using: &rng)
            lon = near.lon + Double.random(in: -0.02...0.02, using: &rng)
        default:
            if let same = places.randomElement(using: &rng) {
                lat = same.lat; lon = same.lon
            } else {
                lat = latRange.lowerBound; lon = lonRange.lowerBound
            }
        }
        let kind = kinds[Int.random(in: 0..<kinds.count, using: &rng)]
        places.append(makePlace("p\(i)", kind, lat: lat, lon: lon))
    }
    return places
}

/// A deterministic predicate keeping places whose numeric id is not a multiple of three.
@Sendable private func keepsTwoThirds(_ place: Place) -> Bool {
    let number = Int(place.id.dropFirst()) ?? 0
    return number % 3 != 0
}

@Suite("Place catalog")
struct PlaceCatalogTests {
    @Test func `nearest matches a brute-force scan on randomised NZ data`() {
        var rng = SplitMix64(seed: 0x5A11_0001)
        let places = randomPlaces(count: 4_000, rng: &rng, latRange: -47.3 ... -34.4, lonRange: 166.4 ... 178.6)
        let catalog = PlaceCatalog(places: places)
        let limits = [0, 1, 3, 20, 75, 5_000]
        let radii: [Double?] = [nil, 0, 800, 5_000, 40_000, 400_000]
        var checked = 0
        for q in 0..<600 {
            let origin: Coordinate
            switch q % 6 {
            case 0: // far outside the data: Tasman Sea, Pacific, Chathams, Australia
                origin = [Coordinate(lat: -40, lon: 160), Coordinate(lat: -30, lon: -170),
                          Coordinate(lat: -43.95, lon: -176.56), Coordinate(lat: -33.87, lon: 151.21),
                          Coordinate(lat: -52.5, lon: 169.1)][q / 6 % 5]
            case 1: // exactly on a place
                origin = places[Int.random(in: 0..<places.count, using: &rng)].coordinate
            default:
                origin = Coordinate(lat: Double.random(in: -48 ... -33.5, using: &rng),
                                    lon: Double.random(in: 165.5 ... 179.5, using: &rng))
            }
            var kinds = Set<PlaceKind>()
            for kind in PlaceKind.allCases where Bool.random(using: &rng) { kinds.insert(kind) }
            if q % 11 == 0 { kinds = [] }
            if q % 7 == 0 { kinds = Set(PlaceKind.allCases) }
            let limit = limits[q % limits.count]
            let within = radii[(q / limits.count) % radii.count]
            let useMatching = q % 3 == 0
            let matching: (@Sendable (Place) -> Bool)? = useMatching ? keepsTwoThirds : nil

            let got = catalog.nearest(kinds, to: origin, limit: limit, within: within, matching: matching)
            let want = bruteForce(places, kinds: kinds, origin: origin, limit: limit, within: within, matching: matching)
            #expect(got.map(\.id) == want.map(\.id), "query \(q) origin \(origin) kinds \(kinds.count) limit \(limit) within \(String(describing: within))")
            #expect(got.map(\.distanceMeters) == want.map(\.distanceMeters))
            checked += 1
        }
        #expect(checked == 600)
    }

    @Test func `nearest is exact for data straddling the antimeridian`() {
        // Chatham Islands sit at -176.5, the mainland at up to 178.6: the grid must keep them
        // adjacent and still prune correctly.
        var rng = SplitMix64(seed: 0x5A11_0002)
        var places: [Place] = []
        for i in 0..<1_500 {
            let east = Bool.random(using: &rng)
            let lon = east ? Double.random(in: 177 ... 180, using: &rng) : Double.random(in: -180 ... -175.5, using: &rng)
            places.append(makePlace("a\(i)", .toilet, lat: Double.random(in: -45 ... -43, using: &rng), lon: lon))
        }
        let catalog = PlaceCatalog(places: places)
        for q in 0..<200 {
            let origin = Coordinate(lat: Double.random(in: -46 ... -42, using: &rng),
                                    lon: q % 2 == 0 ? Double.random(in: 176 ... 180, using: &rng) : Double.random(in: -180 ... -174, using: &rng))
            let limit = [1, 10, 40][q % 3]
            let got = catalog.nearest([.toilet], to: origin, limit: limit)
            let want = bruteForce(places, kinds: [.toilet], origin: origin, limit: limit, within: nil, matching: nil)
            #expect(got.map(\.id) == want.map(\.id))
        }
    }

    @Test func `a limit larger than the result set returns everything that qualifies`() {
        let places = [
            makePlace("a", .gym, lat: -41.29, lon: 174.78),
            makePlace("b", .gym, lat: -41.30, lon: 174.77),
            makePlace("c", .fuel, lat: -41.28, lon: 174.76),
        ]
        let catalog = PlaceCatalog(places: places)
        let hits = catalog.nearest([.gym], to: Coordinate(lat: -41.2865, lon: 174.7762), limit: 50)
        #expect(hits.map(\.id) == ["a", "b"])
        #expect(catalog.nearest([.gym, .fuel], to: Coordinate(lat: -41.2865, lon: 174.7762), limit: 50).count == 3)
    }

    @Test func `an empty catalog and empty queries return nothing`() {
        let origin = Coordinate(lat: -41.2865, lon: 174.7762)
        #expect(PlaceCatalog.empty.nearest(Set(PlaceKind.allCases), to: origin).isEmpty)
        #expect(PlaceCatalog.empty.place(id: "x") == nil)
        let catalog = PlaceCatalog(places: [makePlace("a", .gym, lat: -41.29, lon: 174.78)])
        #expect(catalog.nearest([], to: origin).isEmpty)
        #expect(catalog.nearest([.gym], to: origin, limit: 0).isEmpty)
        #expect(catalog.nearest([.gym], to: origin, limit: -3).isEmpty)
        #expect(catalog.nearest([.camp], to: origin).isEmpty)
        #expect(catalog.nearest([.gym], to: Coordinate(lat: .nan, lon: 174)).isEmpty)
    }

    @Test func `within keeps places exactly on the radius and drops those beyond`() {
        let origin = Coordinate(lat: -41.2865, lon: 174.7762)
        let place = makePlace("a", .gym, lat: -41.30, lon: 174.79)
        let d = Geo.distance(origin, place.coordinate)
        let catalog = PlaceCatalog(places: [place])
        #expect(catalog.nearest([.gym], to: origin, within: d).count == 1)
        #expect(catalog.nearest([.gym], to: origin, within: d.nextDown).isEmpty)
    }

    @Test func `place by id uses the first place with that id`() {
        let catalog = PlaceCatalog(places: [
            makePlace("dup", .gym, lat: -41, lon: 174, name: "First"),
            makePlace("dup", .gym, lat: -42, lon: 173, name: "Second"),
            makePlace("other", .fuel, lat: -40, lon: 175),
        ])
        #expect(catalog.place(id: "dup")?.name == "First")
        #expect(catalog.place(id: "other")?.kind == .fuel)
        #expect(catalog.place(id: "missing") == nil)
        let hit = catalog.hit(id: "other", from: Coordinate(lat: -40, lon: 175))
        #expect(hit?.distanceMeters == 0)
    }

    @Test func `load decodes a places file and indexes it`() async throws {
        let file = PlacesFile(version: 1, generated: "2026-12-15", counts: ["osm": 2], places: [
            makePlace("osm:n1", .supermarket, lat: -38.6857, lon: 176.0702, name: "PAK'nSAVE Taupō"),
            makePlace("osm:n2", .fuel, lat: -38.69, lon: 176.08, fuel: FuelInfo(diesel: true, tier: .discount)),
        ])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sally-places-\(UUID().uuidString).json")
        try JSONEncoder().encode(file).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let catalog = try PlaceCatalog.load(from: url)
        #expect(catalog.generated == "2026-12-15")
        #expect(catalog.counts == ["osm": 2])
        #expect(catalog.place(id: "osm:n1")?.name == "PAK'nSAVE Taupō")
        let background = try await PlaceCatalog.loading(from: url)
        #expect(background.places == catalog.places)
        #expect(throws: (any Error).self) { try PlaceCatalog.decode(Data("{}".utf8)) }
    }

    @Test func `smoke test on a trimmed copy of the real dataset`() throws {
        // Every place within 30 km of Taupō and Wellington from App/Resources/places.json.
        let catalog = try PlaceCatalog.load(from: fixtureURL("places_trimmed.json"))
        #expect(catalog.places.count > 500)
        let taupo = Coordinate(lat: -38.6857, lon: 176.0702)
        let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
        for origin in [taupo, wellington] {
            for kind in PlaceKind.allCases {
                let got = catalog.nearest([kind], to: origin, limit: 10)
                let want = bruteForce(catalog.places, kinds: [kind], origin: origin, limit: 10, within: nil, matching: nil)
                #expect(got.map(\.id) == want.map(\.id))
            }
            for essential in Essential.allCases {
                let hits = catalog.answers(for: essential, near: origin, profile: TravelProfile(), limit: 5)
                #expect(!hits.isEmpty, "\(essential) near \(origin)")
                #expect(hits.allSatisfy { $0.place.kind == essential.primaryKind })
            }
        }
        for place in catalog.places {
            #expect(catalog.place(id: place.id)?.id == place.id)
        }
        // Taupō: the free Reid's Farm site outranks the holiday parks closer to town.
        let sleep = catalog.answers(for: .sleep, near: taupo, profile: TravelProfile(), limit: 3)
        #expect(sleep.first?.place.camp?.fee == .free)
    }

    @Test func `nearest is fast enough for every location update`() {
        var rng = SplitMix64(seed: 0x5A11_0003)
        let places = randomPlaces(count: 10_000, rng: &rng, latRange: -47.3 ... -34.4, lonRange: 166.4 ... 178.6)
        let start = Date()
        let catalog = PlaceCatalog(places: places)
        let built = Date().timeIntervalSince(start)
        let queries = 500
        let qStart = Date()
        var total = 0
        for _ in 0..<queries {
            let origin = Coordinate(lat: Double.random(in: -46.5 ... -35, using: &rng),
                                    lon: Double.random(in: 167 ... 178, using: &rng))
            for kinds: Set<PlaceKind> in [[.gym], [.camp], [.supermarket], [.fuel], [.toilet, .shower, .water, .dumpStation]] {
                total += catalog.nearest(kinds, to: origin, limit: 20).count
            }
        }
        let perUpdate = Date().timeIntervalSince(qStart) / Double(queries)
        #expect(total > 0)
        // Generous bounds for unoptimised debug builds on a loaded machine. Typical: index
        // build ~20 ms, one update for five kind groups well under 1 ms.
        #expect(built < 2)
        #expect(perUpdate < 0.02, "one location update took \(perUpdate * 1000) ms")
    }
}

@Suite("Geometry")
struct GeoTests {
    @Test func `distance between Wellington and Auckland is about 494 km`() {
        let d = Geo.distance(Coordinate(lat: -41.2865, lon: 174.7762), Coordinate(lat: -36.8485, lon: 174.7633))
        #expect(abs(d - 493_500) < 1_500)
    }

    @Test func `distance across the antimeridian is short`() {
        let d = Geo.distance(Coordinate(lat: -44, lon: 179.9), Coordinate(lat: -44, lon: -179.9))
        #expect(d < 20_000)
    }

    @Test(arguments: [
        (0.0, "N"), (22.4 as Double, "N"), (22.6, "NE"), (90, "E"), (180, "S"), (270, "W"), (337.6, "N"),
        (359.9, "N"), (-45, "NW"), (720 + 90, "E"),
    ] as [(Double, String)])
    func `compass points`(bearing: Double, expected: String) {
        #expect(Geo.compassPoint(bearing) == expected)
    }

    @Test func `bearing from Wellington to Auckland is roughly north`() {
        let b = Geo.bearing(from: Coordinate(lat: -41.2865, lon: 174.7762), to: Coordinate(lat: -36.8485, lon: 174.7633))
        #expect(b > 358 || b < 2)
        #expect(Geo.compassWord(135) == "south-east")
    }

    @Test func `rough drive minutes`() {
        #expect(Geo.roughDriveMinutes(distanceMeters: 0) == 1)
        #expect(Geo.roughDriveMinutes(distanceMeters: 1_000) == 2)  // 1.35 km at 35 km/h
        #expect(Geo.roughDriveMinutes(distanceMeters: 100_000) == 108)  // 135 km at 75 km/h
        #expect(Geo.roughDriveMinutes(distanceMeters: -5) == 1)
    }
}

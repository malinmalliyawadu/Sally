import Foundation
import Testing
@testable import SallyCore

private func sight(_ id: String, _ kind: PlaceKind, lat: Double, lon: Double, notability: Int, walk: WalkInfo? = nil) -> Place {
    Place(
        id: id, kind: kind, name: id, lat: lat, lon: lon,
        sight: SightInfo(notability: notability, walk: walk), source: .osm
    )
}

@Suite("Discover")
struct DiscoverTests {
    static let taupo = Coordinate(lat: -38.6857, lon: 176.0702)

    static func fixture() throws -> PlaceCatalog {
        try PlaceCatalog.load(from: [fixtureURL("places_trimmed.json"), fixtureURL("discover_trimmed.json")])
    }

    // MARK: Decoding

    @Test func `the discover fixture decodes with sight details on every place`() throws {
        let file = try JSONDecoder().decode(PlacesFile.self, from: Data(contentsOf: fixtureURL("discover_trimmed.json")))
        #expect(!file.places.isEmpty)
        for place in file.places {
            #expect(place.kind.isDiscovery, "\(place.id) is \(place.kind)")
            let sight = try #require(place.sight, "\(place.id) has no sight")
            #expect((0...100).contains(sight.notability))
            if sight.walk != nil { #expect(place.kind == .walk) }
        }
        let huka = try #require(file.places.first { $0.name == "Huka Falls" })
        #expect(huka.kind == .waterfall)
        #expect(huka.sight?.wikipedia == "en:Huka Falls")
        let crossing = try #require(file.places.first { $0.name == "Tongariro Alpine Crossing" })
        #expect(crossing.sight?.walk?.difficulty == .intermediate)
        #expect(crossing.sight?.walk?.maxDifficulty == .expert)
        #expect(crossing.sight?.walk?.minMinutes == 420)
    }

    @Test func `places json without sight blocks still decodes, and essentials carry none`() throws {
        let file = try JSONDecoder().decode(PlacesFile.self, from: Data(contentsOf: fixtureURL("places_trimmed.json")))
        #expect(file.places.count > 100)
        #expect(file.places.allSatisfy { $0.sight == nil && $0.kind.isEssential })
    }

    @Test func `unknown walk values decode as nil instead of failing the file`() throws {
        let json = Data("""
        {"notability":40,"walk":{"type":"canoeJourney","route":"zigzag","difficulty":"easy","dogs":"cats","minMinutes":30,"maxMinutes":45},"fee":"donation"}
        """.utf8)
        let info = try JSONDecoder().decode(SightInfo.self, from: json)
        #expect(info.notability == 40)
        #expect(info.fee == nil)
        let walk = try #require(info.walk)
        #expect(walk.type == nil)
        #expect(walk.route == nil)
        #expect(walk.dogs == nil)
        #expect(walk.difficulty == .easy)
        #expect(walk.maxMinutes == 45)
    }

    @Test func `sight info round-trips through JSON with the pipeline's keys`() throws {
        let info = SightInfo(
            notability: 72, category: "Museum", summary: "A museum.",
            walk: WalkInfo(type: .shortWalk, minMinutes: 30, maxMinutes: 30, route: .returnTrip, difficulty: .easy),
            heightMeters: 11, fee: .free, wikipedia: "en:Te Papa", wikidata: "Q915603"
        )
        let data = try JSONEncoder().encode(info)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["notability", "category", "summary", "walk", "heightMeters", "fee", "wikipedia", "wikidata"])
        let walk = try #require(object["walk"] as? [String: Any])
        #expect(walk["route"] as? String == "return")
        #expect(try JSONDecoder().decode(SightInfo.self, from: data) == info)
    }

    // MARK: Kinds

    @Test func `essentials stay exactly the eight kinds they were`() {
        #expect(PlaceKind.essentialKinds == [.gym, .camp, .supermarket, .fuel, .toilet, .shower, .dumpStation, .water])
        #expect(PlaceKind.discoveryKinds == Set(PlaceKind.allCases).subtracting(PlaceKind.essentialKinds))
        #expect(PlaceKind.discoveryKinds.count == 7)
        for kind in PlaceKind.allCases {
            #expect(kind.isEssential != kind.isDiscovery)
        }
        #expect(PlaceKind.topUps.allSatisfy { $0.isEssential })
        let related = Essential.allCases.flatMap { $0.relatedKinds }
        #expect(related.allSatisfy { $0.isEssential })
    }

    // MARK: Ranking

    @Test func `a famous place further away beats a nothing place close by`() {
        let origin = Coordinate(lat: -41.0, lon: 174.0)
        let nothing = sight("nothing", .viewpoint, lat: -41.018, lon: 174.0, notability: 20)   // about 2 km
        let famous = sight("famous", .waterfall, lat: -41.108, lon: 174.0, notability: 90)     // about 12 km
        let catalog = PlaceCatalog(places: [nothing, famous])
        let hits = catalog.discover(near: origin)
        #expect(hits.map(\.id) == ["famous", "nothing"])
        // The real distance is reported, whatever decided the order.
        #expect(abs(hits[0].distanceMeters - 12_000) < 100)
    }

    @Test func `between equals, nearer wins`() {
        let origin = Coordinate(lat: -41.0, lon: 174.0)
        let near = sight("near", .beach, lat: -41.01, lon: 174.0, notability: 50)
        let far = sight("far", .beach, lat: -41.05, lon: 174.0, notability: 50)
        #expect(PlaceCatalog(places: [far, near]).discover(near: origin).map(\.id) == ["near", "far"])
    }

    @Test func `the ranking constants say what the documentation says`() {
        #expect(DiscoverRanking.handicapMeters(notability: 100) == 0)
        #expect(DiscoverRanking.handicapMeters(notability: 0) == 20_000)
        #expect(DiscoverRanking.handicapMeters(notability: nil) == 20_000)
        #expect(DiscoverRanking.handicapMeters(notability: 150) == 0)
        #expect(DiscoverRanking.effectiveDistance(12_000, notability: 90) < DiscoverRanking.effectiveDistance(2_000, notability: 20))
    }

    @Test func `discover filters kinds, notability and radius, and ignores essentials`() throws {
        let origin = Coordinate(lat: -41.0, lon: 174.0)
        let places = [
            sight("walk", .walk, lat: -41.01, lon: 174.0, notability: 60),
            sight("low", .viewpoint, lat: -41.0, lon: 174.001, notability: 10),
            sight("faraway", .sight, lat: -42.0, lon: 174.0, notability: 100),
            makePlace("loo", .toilet, lat: -41.0, lon: 174.0),
        ]
        let catalog = PlaceCatalog(places: places)
        #expect(catalog.discover(near: origin).map(\.id) == ["walk", "low"])
        #expect(catalog.discover(near: origin, within: nil).map(\.id) == ["walk", "low", "faraway"])
        #expect(catalog.discover(near: origin, minimumNotability: 50).map(\.id) == ["walk"])
        #expect(catalog.discover(near: origin, kinds: [.viewpoint, .toilet]).map(\.id) == ["low"])
        #expect(catalog.discover(near: origin, limit: 1).map(\.id) == ["walk"])
        #expect(catalog.discover(near: origin, limit: 0).isEmpty)
    }

    @Test func `discover matches a brute-force ranking on the fixture`() throws {
        let catalog = try Self.fixture()
        for origin in [Self.taupo, Coordinate(lat: -44.6717, lon: 167.9255), Coordinate(lat: -41.2865, lon: 174.7762)] {
            var scored: [(index: Int, id: String, score: Double)] = []
            for (index, place) in catalog.places.enumerated() where place.kind.isDiscovery {
                let distance = Geo.distance(origin, place.coordinate)
                guard distance <= DiscoverRanking.defaultRadiusMeters else { continue }
                scored.append((index, place.id, DiscoverRanking.effectiveDistance(distance, notability: place.sight?.notability)))
            }
            scored.sort { $0.score < $1.score || ($0.score == $1.score && $0.index < $1.index) }
            let expected = scored.prefix(10).map(\.id)
            #expect(expected.count == 10)
            #expect(catalog.discover(near: origin, limit: 10).map(\.id) == Array(expected))
        }
    }

    @Test func `Huka Falls and its walks lead Discover in Taupō`() throws {
        let hits = try Self.fixture().discover(near: Self.taupo, limit: 3)
        #expect(hits.count == 3)
        #expect(hits.allSatisfy { $0.place.name.contains("Huka Falls") })
        #expect(hits.contains { $0.place.kind == .waterfall })
    }

    // MARK: Merging must not change the essentials

    @Test func `adding discover json never changes nearest or answers`() throws {
        let essentialsOnly = try PlaceCatalog.load(from: fixtureURL("places_trimmed.json"))
        let merged = try Self.fixture()
        #expect(merged.places.count > essentialsOnly.places.count)
        let profile = TravelProfile()
        for origin in [Self.taupo, Coordinate(lat: -41.2865, lon: 174.7762), Coordinate(lat: -45.0312, lon: 168.6626)] {
            for essential in Essential.allCases {
                #expect(
                    merged.answers(for: essential, near: origin, profile: profile).map(\.id)
                        == essentialsOnly.answers(for: essential, near: origin, profile: profile).map(\.id)
                )
            }
            let everyEssential = Set(PlaceKind.essentialKinds)
            #expect(merged.nearest(everyEssential, to: origin, limit: 50).map(\.id) == essentialsOnly.nearest(everyEssential, to: origin, limit: 50).map(\.id))
        }
    }

    @Test func `merging catalogs keeps the first place for a shared id and sums counts`() {
        let a = PlaceCatalog(places: [makePlace("x", .toilet, lat: -41, lon: 174, name: "First")], generated: "2026-12-15", counts: ["osm": 1])
        let b = PlaceCatalog(places: [makePlace("x", .toilet, lat: -41, lon: 174, name: "Second"), sight("s", .beach, lat: -41, lon: 174, notability: 30)], generated: "2026-12-16", counts: ["osm": 2])
        let merged = a.merging(b)
        #expect(merged.place(id: "x")?.name == "First")
        #expect(merged.place(id: "s")?.kind == .beach)
        #expect(merged.counts == ["osm": 3])
        #expect(merged.generated == "2026-12-15")
        #expect(merged.count(of: .beach) == 1)
    }
}

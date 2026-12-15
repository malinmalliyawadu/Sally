import Foundation
import Testing
@testable import SallyCore

/// The front page is out in the land: a museum or attraction leads only when it is close and
/// truly notable (Te Papa), or on his list, and one far away turns up only rarely further down.
@Suite("Which ideas may lead")
struct LeadRuleTests {
    static let places: [(String, Coordinate)] = [
        ("Queenstown", Coordinate(lat: -45.0312, lon: 168.6626)),
        ("Wellington", Coordinate(lat: -41.2865, lon: 174.7762)),
        ("Taupō", Coordinate(lat: -38.6857, lon: 176.0702)),
        ("Christchurch", Coordinate(lat: -43.5321, lon: 172.6362)),
        ("Auckland", Coordinate(lat: -36.8485, lon: 174.7633)),
        ("Haast", Coordinate(lat: -43.8806, lon: 169.0420)),
    ]

    @Test func `over a fortnight the lead is out in the land and far museums are rare`() throws {
        let catalog = ShippedData.catalog
        for (name, origin) in Self.places {
            var farBuilt: [String: Int] = [:]
            for d in 0..<14 {
                let now = nz(2026, 12, 15 + d, 9)
                let ideas = DayIdeas.ideas(from: .init(catalog: catalog, origin: origin, now: now, towns: ShippedData.towns), limit: 5)
                #expect(ideas.count >= 3, "\(name), day \(d + 1): only \(ideas.count)")
                let lead = try #require(ideas.first, "\(name), day \(d + 1)")
                let place = try #require(lead.hero.placeID.flatMap { catalog.place(id: $0) }, "\(name), day \(d + 1)")
                let built = !place.isOutInTheLand
                #expect(
                    !built || ((lead.driveMinutes ?? 0) <= DayIdeas.builtLeadMaxDrive && place.notability >= DayIdeas.builtLeadMinNotability),
                    "\(name), day \(d + 1): \(place.name) leads, \(lead.driveText)"
                )
                for idea in ideas {
                    guard let p = idea.hero.placeID.flatMap({ catalog.place(id: $0) }), !p.isOutInTheLand,
                          (idea.driveMinutes ?? 0) > DayIdeas.builtFarDrive else { continue }
                    farBuilt[p.name, default: 0] += 1
                }
            }
            for (place, days) in farBuilt {
                #expect(days <= 3, "\(name): \(place) on \(days) of 14 days")
            }
        }
    }

    @Test func `Queenstown leads with the land, not the toy museum`() throws {
        let catalog = ShippedData.catalog
        let queenstown = Self.places[0].1
        var shown: [String: Int] = [:]
        for d in 0..<14 {
            let ideas = DayIdeas.ideas(
                from: .init(catalog: catalog, origin: queenstown, now: nz(2026, 12, 15 + d, 9), towns: ShippedData.towns), limit: 5
            )
            for idea in ideas { shown[idea.hero.name, default: 0] += 1 }
            #expect(ideas.first?.hero.name != "National Transport and Toy Museum")
        }
        #expect(shown["National Transport and Toy Museum", default: 0] <= 2)
        #expect(shown["Lumsden Heritage Trust", default: 0] <= 2)
        #expect(shown["Cardrona Bra Fence", default: 0] <= 3)
    }

    static func museum(_ id: String, lat: Double, lon: Double, notability: Int) -> Place {
        Place(id: id, kind: .sight, name: "\(id.capitalized) Museum", lat: lat, lon: lon, locality: "Somewhere",
              hours: "Mo-Su 09:00-17:00", sight: SightInfo(notability: notability, category: "Museum", fee: .free), source: .osm)
    }

    @Test func `with nothing out in the land, a museum may still lead`() throws {
        let origin = Coordinate(lat: -40.35, lon: 175.61)
        let far = Self.museum("alpha", lat: -40.75, lon: 175.61, notability: 70)  // some 45 km off
        // A fuel station beside it says a van can get there.
        let catalog = PlaceCatalog(places: [far, makePlace("fuel", .fuel, lat: -40.751, lon: 175.611)])
        let ideas = DayIdeas.ideas(from: .init(catalog: catalog, origin: origin, now: nz(2026, 12, 16, 9)), limit: 3)
        #expect(ideas.first?.hero.placeID == far.id)
    }

    @Test func `a museum on his list may lead from further away`() throws {
        let catalog = ShippedData.catalog
        let toys = try #require(catalog.places.first { $0.name == "National Transport and Toy Museum" })
        let spot = SavedSpot(id: "s", name: toys.name, coordinate: toys.coordinate, listName: "Want to go", placeID: toys.id)
        let queenstown = Self.places[0].1
        var led = 0
        for d in 0..<7 {
            let ideas = DayIdeas.ideas(
                from: .init(catalog: catalog, origin: queenstown, now: nz(2026, 12, 15 + d, 9), saved: [spot], towns: ShippedData.towns),
                limit: 5
            )
            if ideas.first?.hero.placeID == toys.id { led += 1 }
            #expect(ideas.contains { $0.hero.placeID == toys.id }, "day \(d + 1)")
        }
        #expect(led >= 1)
    }

    @Test func `what counts as out in the land`() {
        func sight(_ category: String?, _ name: String = "Something") -> Place {
            Place(id: "x", kind: .sight, name: name, lat: -41, lon: 175, sight: SightInfo(notability: 60, category: category), source: .osm)
        }
        #expect(sight("Wildlife").isOutInTheLand)
        #expect(sight("Geothermal area").isOutInTheLand)
        #expect(sight("Botanic garden").isOutInTheLand)
        #expect(!sight("Museum").isOutInTheLand)
        #expect(!sight("Theme park").isOutInTheLand)
        #expect(!sight("Gondola").isOutInTheLand)
        #expect(!sight(nil, "Cardrona Bra Fence").isOutInTheLand)
        #expect(sight(nil, "Elephant Rocks").isOutInTheLand)
        #expect(!sight("Historic site", "Premier House").isOutInTheLand)
        #expect(makePlace("w", .walk, lat: -41, lon: 175).isOutInTheLand)
        #expect(makePlace("b", .beach, lat: -41, lon: 175).isOutInTheLand)
    }
}

import Foundation
import Testing
@testable import SallyCore

/// Taupō town centre.
private let origin = Coordinate(lat: -38.6857, lon: 176.0702)

private func north(_ km: Double) -> Double { origin.lat + km / 111.195 }

private func camp(_ id: String, km: Double, _ info: CampInfo) -> Place {
    makePlace(id, .camp, lat: north(km), lon: origin.lon, camp: info)
}

private func store(_ id: String, km: Double, _ tier: SupermarketTier?, category: String? = nil, brand: String? = nil) -> Place {
    Place(
        id: id, kind: .supermarket, name: id, brand: brand, lat: north(km), lon: origin.lon, locality: "Taupō",
        supermarket: tier.map { SupermarketInfo(tier: $0, category: category) }, source: .osm
    )
}

@Suite("Camp venues and prices")
struct CampVenueTests {
    @Test(arguments: [
        ("$15", "$15"),
        ("$15 per night", "$15"),
        ("From $45 a night", "$45"),
        ("$45-$220", "$45"),
        ("$30 per night, day parking $5 per hour", "$30"),
        ("Adult $10.50, child $5", "$10.50"),
    ])
    func `a nightly price is read from the cost text`(text: String, price: String) {
        #expect(CampInfo.nightlyPrice(in: text) == price)
    }

    @Test(arguments: ["$5 per hour", "$2/hr", "$10 donation", "Koha $5", "Power $8 extra", "$150 per week", "Showers $2", "Free"])
    func `a figure that is not a nightly price is never taken as one`(text: String) {
        #expect(CampInfo.nightlyPrice(in: text) == nil)
    }

    @Test func `an hourly car park never shortens to a bare price`() {
        let info = CampInfo(type: .other, fee: .paid, costText: "$5 per hour", venue: .carPark)
        #expect(info.shortCostAndType == "Car park, $5 per hour")
        #expect(info.nightlyPrice == nil)
    }

    @Test func `a car park with a stated nightly price leads with it`() {
        let info = CampInfo(type: .other, fee: .paid, costText: "$30 per night, day parking $5 per hour", venue: .carPark)
        #expect(info.shortCostAndType == "Car park, $30")
        #expect(info.displayName == "Overnight parking")
    }

    @Test func `venues name the place honestly`() {
        #expect(CampInfo(type: .other, fee: .paid, venue: .motel).displayName == "Motel with van sites")
        #expect(CampInfo(type: .holidayPark, fee: .paid, venue: .pub).displayName == "Pub with van sites")
        #expect(CampInfo(type: .other, fee: .paid, venue: .showground).shortCostAndType == "Showground")
        #expect(CampInfo(type: .holidayPark, fee: .paid).displayName == CampType.holidayPark.displayName)
        // A venue never relabels a DOC or freedom site.
        #expect(CampInfo(type: .freedom, fee: .free, venue: .carPark).displayName == CampType.freedom.displayName)
        for venue in CampVenue.allCases {
            #expect(!venue.displayName.isEmpty && !venue.shortName.isEmpty && !venue.symbolName.isEmpty)
        }
    }

    @Test func `a venue's pictogram replaces the generic camp one`() {
        let pub = camp("pub", km: 1, CampInfo(type: .other, fee: .paid, venue: .pub))
        #expect(pub.symbolName == CampVenue.pub.symbolName)
        #expect(pub.subtitleParts.first == "Pub with van sites")
    }

    @Test func `marginal means a paid car park or any other venue`() {
        #expect(CampInfo(type: .other, fee: .paid, venue: .carPark).isMarginal)
        #expect(!CampInfo(type: .freedom, fee: .free, venue: .carPark).isMarginal)
        #expect(CampInfo(type: .other, fee: .paid, venue: .motel).isMarginal)
        #expect(!CampInfo(type: .holidayPark, fee: .paid).isMarginal)
        #expect(!CampInfo(type: .doc, fee: .paid).isMarginal)
    }

    @Test func `venue decodes leniently and stays optional`() throws {
        let known = try JSONDecoder().decode(CampInfo.self, from: Data(#"{"type":"other","fee":"paid","venue":"motel"}"#.utf8))
        #expect(known.venue == .motel)
        let unknown = try JSONDecoder().decode(CampInfo.self, from: Data(#"{"type":"other","fee":"paid","venue":"castle"}"#.utf8))
        #expect(unknown.venue == nil)
        let absent = try JSONDecoder().decode(CampInfo.self, from: Data(#"{"type":"doc","fee":"free"}"#.utf8))
        #expect(absent.venue == nil)
        let info = CampInfo(type: .other, fee: .paid, costText: "$20", venue: .club)
        #expect(try JSONDecoder().decode(CampInfo.self, from: JSONEncoder().encode(info)) == info)
    }
}

@Suite("Sleep ranking")
struct SleepRankingTests {
    private let catalog = PlaceCatalog(places: [
        camp("carpark", km: 0.4, CampInfo(type: .other, fee: .paid, costText: "$5 per hour", selfContainedOnly: false, venue: .carPark)),
        camp("motel", km: 1, CampInfo(type: .other, fee: .paid, venue: .motel)),
        camp("holiday", km: 8, CampInfo(type: .holidayPark, fee: .paid)),
        camp("free", km: 15, CampInfo(type: .freedom, fee: .free, selfContainedOnly: false)),
    ])

    @Test func `free and legal first, proper camps next, marginal places behind`() {
        let ids = catalog.answers(for: .sleep, near: origin, profile: TravelProfile()).map(\.id)
        #expect(ids == ["free", "holiday", "carpark", "motel"])
    }

    @Test func `strictly nearest still puts marginal places behind proper camps`() {
        let ids = catalog.answers(for: .sleep, near: origin, profile: TravelProfile(preferFreeCamps: false)).map(\.id)
        #expect(ids == ["holiday", "free", "carpark", "motel"])
    }

    @Test func `handicaps only ever add distance`() {
        let marginal = CampInfo(type: .other, fee: .paid, venue: .carPark)
        #expect(CampRanking.handicapMeters(for: marginal) == CampRanking.marginalHandicapMeters)
        #expect(CampRanking.nearestDistance(100, camp: marginal) == 100 + CampRanking.marginalHandicapMeters)
        #expect(CampRanking.nearestDistance(100, camp: CampInfo(type: .holidayPark, fee: .paid)) == 100)
        #expect(CampRanking.marginalHandicapMeters > CampRanking.paidHandicapMeters)
    }
}

@Suite("Supermarket tiers")
struct SupermarketTierTests {
    @Test func `food prefers a full-range supermarket over a nearer small one`() {
        let catalog = PlaceCatalog(places: [
            store("bulk", km: 0.3, .specialty, category: "Bulk and refill"),
            store("metro", km: 0.4, .smallFormat),
            store("full", km: 0.9, .fullRange),
            store("far-full", km: 30, .fullRange),
        ])
        let ids = catalog.answers(for: .food, near: origin, profile: TravelProfile()).map(\.id)
        #expect(ids.first == "full")
        #expect(ids.firstIndex(of: "metro")! < ids.firstIndex(of: "bulk")!)
        // A full-range store a long way off does not beat a small one in town.
        #expect(ids.firstIndex(of: "metro")! < ids.firstIndex(of: "far-full")!)
    }

    @Test func `an untiered store ranks as small format`() {
        #expect(FoodRanking.handicapMeters(for: nil) == FoodRanking.handicapMeters(for: SupermarketInfo(tier: .smallFormat)))
        #expect(FoodRanking.handicapMeters(for: SupermarketInfo(tier: .fullRange)) == 0)
        #expect(FoodRanking.effectiveDistance(500, supermarket: SupermarketInfo(tier: .specialty)) > 500 + FoodRanking.handicapMeters(for: nil))
    }

    @Test func `the subtitle says what kind of store it is`() {
        #expect(store("a", km: 1, .specialty, category: "Asian grocer").subtitleParts == ["Asian grocer", "Taupō"])
        #expect(store("b", km: 1, .smallFormat).subtitleParts == ["Small supermarket", "Taupō"])
        #expect(store("c", km: 1, .fullRange, brand: "New World").subtitleParts == ["New World", "Taupō"])
    }

    @Test func `tier decodes leniently`() throws {
        let unknown = try JSONDecoder().decode(SupermarketInfo.self, from: Data(#"{"tier":"hypermarket"}"#.utf8))
        #expect(unknown.tier == .smallFormat)
        let place = store("d", km: 1, .specialty, category: "Organic store")
        #expect(try JSONDecoder().decode(Place.self, from: JSONEncoder().encode(place)) == place)
    }
}

@Suite("Fuel caveats")
struct FuelCaveatTests {
    @Test func `a truck stop says to check payment`() {
        let p = makePlace("t", .fuel, lat: origin.lat, lon: origin.lon, brand: "Mobil", fuel: FuelInfo(diesel: true, tier: .major, truckStop: true))
        #expect(p.subtitleParts.contains(FuelInfo.truckStopCaveat))
        let q = makePlace("u", .fuel, lat: origin.lat, lon: origin.lon, brand: "Mobil", fuel: FuelInfo(diesel: true, tier: .major))
        #expect(!q.subtitleParts.contains(FuelInfo.truckStopCaveat))
    }
}

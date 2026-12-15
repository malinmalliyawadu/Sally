import Foundation
import SallyCore
import Testing
@testable import Sally

/// The app's side of SallyCore's richer data: camp venues and costs, supermarket ranges,
/// truck stops. The package tests its own words; these test what the app does with them.
struct DataAdoptionTests {
    let origin = Coordinate(lat: -41.2865, lon: 174.7762)

    func camp(_ type: CampType, fee: Fee, cost: String? = nil, venue: CampVenue? = nil) -> CampInfo {
        CampInfo(type: type, fee: fee, costText: cost, venue: venue)
    }

    @Test(arguments: [
        ("$5 per hour", "$5 per hour"),
        ("$15 per night", "$15"),
        ("$10 donation", "$10 donation"),
    ])
    func `A row shows a nightly price as its figure and any other charge whole`(cost: String, expected: String) {
        #expect(camp(.holidayPark, fee: .paid, cost: cost).costWord == expected)
    }

    @Test func `A free camp's cost reads free, and a paid car park keeps its unit`() {
        #expect(camp(.freedom, fee: .free).costWord == "free")
        let carPark = camp(.other, fee: .paid, cost: "$5 per hour", venue: .carPark)
        #expect(!carPark.shortCostAndType.contains("per hour per hour"))
        #expect(carPark.shortCostAndType.hasSuffix("$5 per hour"))
    }

    @Test func `Food lists put a full supermarket ahead of a slightly closer small one`() {
        let full = Place(id: "osm:full", kind: .supermarket, name: "New World", lat: 0, lon: 0,
                         supermarket: SupermarketInfo(tier: .fullRange), source: .osm)
        let small = Place(id: "osm:small", kind: .supermarket, name: "Four Square", lat: 0, lon: 0,
                          supermarket: SupermarketInfo(tier: .smallFormat), source: .osm)
        let fullRank = CategoryListing.rankingDistance(full, distance: 2_000, category: .food, sallyOrder: false)
        let smallRank = CategoryListing.rankingDistance(small, distance: 1_000, category: .food, sallyOrder: false)
        #expect(fullRank < smallRank)
    }

    @Test func `Nearest-first sleep still puts a paid car park behind a campground`() {
        let carPark = Place(id: "osm:park", kind: .camp, name: "Car park", lat: 0, lon: 0,
                            camp: camp(.other, fee: .paid, cost: "$5 per hour", venue: .carPark), source: .osm)
        let campground = Place(id: "osm:camp", kind: .camp, name: "Campground", lat: 0, lon: 0,
                               camp: camp(.holidayPark, fee: .paid), source: .osm)
        let parkRank = CategoryListing.rankingDistance(carPark, distance: 500, category: .sleep, sallyOrder: false)
        let campRank = CategoryListing.rankingDistance(campground, distance: 8_000, category: .sleep, sallyOrder: false)
        #expect(campRank < parkRank)
        #expect(parkRank == 500 + CampRanking.marginalHandicapMeters)
    }

    @Test func `A truck stop carries a caution plate in its own words, and others do not`() {
        let truckStop = Place(id: "osm:ts", kind: .fuel, name: "Truck stop", lat: 0, lon: 0,
                              fuel: FuelInfo(diesel: true, tier: .standard, truckStop: true), source: .osm)
        let station = Place(id: "osm:st", kind: .fuel, name: "Station", lat: 0, lon: 0,
                            fuel: FuelInfo(diesel: true, tier: .discount), source: .osm)
        #expect(StatusPlate.Kind.caution(for: truckStop) == .caution("Truck stop, check payment"))
        #expect(StatusPlate.Kind.caution(for: station) == nil)
        #expect(CarPlayContent.qualifier(for: truckStop, now: .now) == "Truck stop, check payment")
    }
}

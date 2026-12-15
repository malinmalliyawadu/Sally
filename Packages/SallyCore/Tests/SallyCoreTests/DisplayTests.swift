import Foundation
import Testing
@testable import SallyCore
#if canImport(AppKit)
import AppKit
#endif

@Suite("Display helpers")
struct DisplayTests {
    static var allSymbols: [String] {
        PlaceKind.allCases.map(\.symbolName) + Essential.allCases.map(\.symbolName)
            + Facility.allCases.map(\.symbolName) + CampType.allCases.map(\.symbolName)
    }

    #if canImport(AppKit)
    @Test(arguments: Set(allSymbols).sorted())
    func `every symbol exists in SF Symbols`(name: String) {
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "missing SF Symbol \(name)")
    }
    #endif

    @Test func `every name is sentence case and free of em dashes`() {
        let names = PlaceKind.allCases.flatMap { [$0.displayName, $0.pluralName] }
            + Essential.allCases.flatMap { [$0.title, $0.question, $0.emptyMessage] }
            + Facility.allCases.map(\.displayName) + CampType.allCases.map(\.displayName)
            + [Fee.free, .paid, .unknown].map(\.displayName) + [FuelTier.discount, .standard, .major].map(\.displayName)
            + WalkDifficulty.allCases.map(\.displayName) + WalkType.allCases.map(\.displayName)
            + WalkRoute.allCases.map(\.displayName) + DogAccess.allCases.map(\.displayName)
        for name in names {
            #expect(!name.isEmpty)
            #expect(!name.contains("\u{2014}"))
            #expect(name.first?.isUppercase == true, "\(name)")
        }
        #expect(FuelTier.discount.displayName == "Discount brand")
        #expect(CampType.doc.displayName == "DOC campsite")
        #expect(PlaceKind.dumpStation.displayName == "Dump station")
        // "Shower" is the essential (gyms); the top-up says what it is.
        #expect(PlaceKind.shower.displayName == "Public shower")
        #expect(PlaceKind.shower.pluralName == "Public showers")
        #expect(PlaceKind.hotPool.pluralName == "Hot pools")
    }

    @Test func `sleep is camping, so its pictogram is the tent`() {
        #expect(Essential.sleep.symbolName == "tent.fill")
        #expect(Essential.sleep.symbolName == PlaceKind.camp.symbolName)
    }

    @Test func `subtitles`() {
        let snap = makePlace("g", .gym, lat: -41, lon: 174, brand: "Snap Fitness", gym: GymInfo(chain: .snap, access24h: true))
        #expect(snap.subtitle == "Snap Fitness - 24 hours")
        let simplicity = makePlace("c", .gym, lat: -41, lon: 174, gym: GymInfo(chain: .cityFitness, access24h: false, isSimplicity: true))
        #expect(simplicity.subtitle == "CityFitness Simplicity")
        let doc = makePlace("d", .camp, lat: -41, lon: 174, camp: CampInfo(type: .doc, fee: .paid, costText: "$15 per night"))
        #expect(doc.subtitle == "DOC campsite - $15 per night")
        let freedom = makePlace("f", .camp, lat: -41, lon: 174, camp: CampInfo(type: .freedom, fee: .free))
        #expect(freedom.subtitle == "Freedom camping - Free")
        let nzmca = makePlace("n", .camp, lat: -41, lon: 174, camp: CampInfo(type: .nzmca, fee: .paid))
        #expect(nzmca.subtitle == "NZMCA park - Members only")
        let unknownFee = makePlace("u", .camp, lat: -41, lon: 174, camp: CampInfo(type: .other, fee: .unknown))
        #expect(unknownFee.subtitle == "Campsite")
        let gull = makePlace("gull", .fuel, lat: -41, lon: 174, brand: "Gull", fuel: FuelInfo(diesel: true, tier: .discount))
        #expect(gull.subtitle == "Gull - Discount brand")
        let z = makePlace("z", .fuel, lat: -41, lon: 174, brand: "Z", fuel: FuelInfo(diesel: false, tier: .major))
        #expect(z.subtitle == "Z - Major brand - No diesel")
        let shop = makePlace("s", .supermarket, lat: -41, lon: 174, brand: "PAK'nSAVE", locality: "Taupō")
        #expect(shop.subtitle == "PAK'nSAVE - Taupō")
        let loo = makePlace("t", .toilet, lat: -41, lon: 174)
        #expect(loo.subtitle == "Toilet")
    }

    @Test func `camp advisory and flags`() {
        let freedom = makePlace("f", .camp, lat: -41, lon: 174, camp: CampInfo(type: .freedom, fee: .free, selfContainedOnly: true))
        #expect(freedom.campAdvisory == "Check the signs on site")
        #expect(freedom.isSelfContainedOnly)
        let unknownFee = makePlace("u", .camp, lat: -41, lon: 174, camp: CampInfo(type: .holidayPark, fee: .unknown))
        #expect(unknownFee.campAdvisory == "Check the signs on site")
        let park = makePlace("p", .camp, lat: -41, lon: 174, camp: CampInfo(type: .holidayPark, fee: .paid, maxStayNights: 2, bookingRequired: true, sites: 1))
        #expect(park.campAdvisory == nil)
        #expect(park.campRules == ["Max 2 nights", "Booking required", "1 site"])
        #expect(makePlace("bare", .camp, lat: -41, lon: 174).campAdvisory == "Check the signs on site")
        #expect(makePlace("s", .supermarket, lat: -41, lon: 174).campAdvisory == nil)
        let nzmca = makePlace("n", .camp, lat: -41, lon: 174, camp: CampInfo(type: .nzmca, fee: .paid))
        #expect(nzmca.isMembersOnly)
        #expect(nzmca.symbolName == "car.fill")
        #expect(!park.isMembersOnly)
    }

    @Test func `diesel text and accessibility label`() {
        #expect(makePlace("a", .fuel, lat: -41, lon: 174, fuel: FuelInfo(diesel: true, tier: .major)).dieselText == "Sells diesel")
        #expect(makePlace("b", .fuel, lat: -41, lon: 174, fuel: FuelInfo(diesel: nil, tier: .major)).dieselText == "Diesel not listed")
        #expect(makePlace("c", .fuel, lat: -41, lon: 174).dieselText == "Diesel not listed")
        #expect(makePlace("d", .gym, lat: -41, lon: 174).dieselText == nil)
        let gym = makePlace("g", .gym, lat: -41, lon: 174, name: "Snap Fitness Timaru")
        #expect(gym.accessibilityLabel(distanceMeters: 2_400, bearing: 45) == "Snap Fitness Timaru, gym, 2.4 kilometres north-east")
        #expect(gym.accessibilityLabel(distanceMeters: nil) == "Snap Fitness Timaru, gym")
    }
}

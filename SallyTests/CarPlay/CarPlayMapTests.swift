import Foundation
import SallyCore
import Testing
@testable import Sally

/// The car's Map tab as plain values: Today on a map. Which pins stand on it and in what
/// order, what each says, what the map is titled, and where the pins rank from as it moves.
@MainActor
struct CarPlayMapTests {
    // 2 pm on a Tuesday in Taupō (NZDT, UTC+13).
    let now = ISO8601DateFormatter().date(from: "2026-12-15T01:00:00Z")!
    let origin = Coordinate(lat: -38.6857, lon: 176.0702)

    let gym = Place(
        id: "snap:1", kind: .gym, name: "Snap Fitness Taupō", brand: "Snap Fitness", lat: -38.69, lon: 176.07,
        hours: "24/7", gym: GymInfo(chain: .snap, access24h: true), source: .snap
    )
    let camp = Place(
        id: "osm:camp", kind: .camp, name: "Reids Farm", lat: -38.66, lon: 176.08,
        camp: CampInfo(type: .freedom, fee: .free, selfContainedOnly: false, maxStayNights: 2), source: .council
    )
    let park = Place(
        id: "osm:park", kind: .camp, name: "Taupō Holiday Park", lat: -38.67, lon: 176.06,
        camp: CampInfo(type: .holidayPark, fee: .paid, selfContainedOnly: false), source: .osm
    )
    let supermarket = Place(
        id: "osm:pak", kind: .supermarket, name: "PAK'nSAVE Taupō", brand: "PAK'nSAVE", lat: -38.69, lon: 176.08,
        hours: "Mo-Su 07:00-22:00", source: .osm
    )
    let station = Place(
        id: "osm:gull", kind: .fuel, name: "Gull Taupō", brand: "Gull", lat: -38.70, lon: 176.09,
        fuel: FuelInfo(diesel: true, tier: .discount), source: .osm
    )
    let falls = Place(
        id: "osm:falls", kind: .waterfall, name: "Huka Falls", lat: -38.65, lon: 176.09,
        sight: SightInfo(notability: 80, heightMeters: 11), source: .osm
    )

    func hit(_ place: Place) -> PlaceHit { PlaceHit(place: place, distanceMeters: Geo.distance(origin, place.coordinate)) }

    func distance(to place: Place) -> String { Format.distance(Geo.distance(origin, place.coordinate)) }

    func step(_ place: Place, role: DayIdea.Step.Role, detail: String? = nil, advisory: String? = nil) -> DayIdea.Step {
        DayIdea.Step(
            role: role, name: place.name, detail: detail, advisory: advisory, placeID: place.id,
            coordinate: place.coordinate, kind: place.kind, distanceFromHeroMeters: 0
        )
    }

    var fallsIdea: DayIdea {
        DayIdea(
            id: "today:osm:falls", occasion: .today,
            hero: DayIdea.Hero(id: "place:osm:falls", name: falls.name, coordinate: falls.coordinate, placeID: falls.id, kind: falls.kind),
            posterTitle: "Huka Falls", kindLabel: "Waterfall", tagline: "", driveMinutes: 10, distanceMeters: 4_200,
            steps: [step(falls, role: .main), step(park, role: .sleep, detail: "Holiday park")],
            listNote: "On your Want to go list", listName: "Want to go"
        )
    }

    func input(status: CarPlayInput.Status = .ready, ideas: [DayIdea] = []) -> CarPlayInput {
        var input = CarPlayInput(status: status, now: now, origin: origin)
        input.area = .near("Taupō")
        input.answers = [
            .shower: [hit(gym)],
            .sleep: [hit(camp), hit(park)],
            .food: [hit(supermarket)],
            .diesel: [hit(station)],
        ]
        input.ideas.ideas = ideas
        input.ideas.places = Dictionary(uniqueKeysWithValues: [falls, camp, park].map { ($0.id, $0) })
        return input
    }

    // MARK: Following the van

    @Test func `The map is Today: the needs, tonight's camp, the ideas, then the next best`() {
        let map = CarPlayMapContent.map(input(ideas: [fallsIdea]))
        #expect(map.title == "Near Taupō")
        #expect(map.pins.map(\.title) == [
            "Snap Fitness Taupō", "Reids Farm", "PAK'nSAVE Taupō", "Gull Taupō", "Taupō Holiday Park", "Huka Falls",
        ])
    }

    @Test func `Each need's pin says what it is for, and a camp keeps its legal line whole`() {
        let pins = CarPlayMapContent.map(input()).pins
        #expect(pins.map(\.subtitle) == [
            "Shower, \(distance(to: gym))",
            "Sleep, \(distance(to: camp)), free",
            "Food, \(distance(to: supermarket))",
            "Diesel, \(distance(to: station))",
            "Sleep, \(distance(to: park)), holiday park",
        ])
        #expect(pins.map(\.summary) == ["Open 24 hours", "Check the signs on site", "Open until 10 pm", "Discount brand", nil])
        #expect(pins[0].artwork == .spot(symbol: Essential.shower.symbolName))
        #expect(pins[0].selectedArtwork == .selected(symbol: Essential.shower.symbolName))
        #expect(pins[1].id == "place:osm:camp")
        #expect(pins[1].destination == .place(camp, distanceMeters: Geo.distance(origin, camp.coordinate)))
    }

    @Test func `Tonight's camp stands on a sunlight spot, once`() throws {
        let pins = CarPlayMapContent.map(input(ideas: [fallsIdea])).pins
        let tonight = try #require(pins.first { $0.title == "Taupō Holiday Park" })
        #expect(tonight.subtitle == "Tonight, \(distance(to: park)), holiday park")
        #expect(tonight.artwork == .lamp(symbol: park.symbolName))
        #expect(pins.filter { $0.id == "place:osm:park" }.count == 1)
    }

    @Test func `An idea's pin is its place, what it is, and the list it is on`() throws {
        let pin = try #require(CarPlayMapContent.map(input(ideas: [fallsIdea])).pins.first { $0.title == "Huka Falls" })
        #expect(pin.subtitle == "Waterfall, \(distance(to: falls))")
        #expect(pin.summary == "Want to go")
        #expect(pin.artwork == .spot(symbol: falls.discoverySymbol))
        #expect(pin.destination?.place == falls)
    }

    @Test func `The map holds twelve pins at most, a round of each need at a time`() {
        var full = input()
        full.answers = Dictionary(uniqueKeysWithValues: Essential.allCases.map { essential in
            (essential, (0..<6).map { i in
                hit(Place(id: "osm:\(essential):\(i)", kind: .toilet, name: "\(essential) \(i)", lat: -38.6 - Double(i) / 100, lon: 176.07, source: .osm))
            })
        })
        let pins = CarPlayMapContent.map(full).pins
        #expect(pins.count == 12)
        #expect(pins.prefix(4).map(\.title) == Essential.allCases.map { "\($0) 0" })
        #expect(pins[4...7].map(\.title) == Essential.allCases.map { "\($0) 1" })
    }

    // MARK: Title

    @Test func `The title says why there are no pins`() {
        #expect(CarPlayMapContent.map(input(status: .findingLocation)).title == "Finding where you are")
        #expect(CarPlayMapContent.map(input(status: .locationOff)).title == "Location is off for Sally")
        var empty = input()
        empty.answers = [:]
        #expect(CarPlayMapContent.map(empty).title == Essential.nothingNearby)
        #expect(CarPlayMapContent.map(empty).pins.isEmpty)
    }

    // MARK: Moved away from the van

    @Test func `Moved away, the needs rank from there and things to see stand in for the ideas`() {
        var moved = input(ideas: [fallsIdea])
        moved.map.anchor = .init(coordinate: Coordinate(lat: -38.99, lon: 175.81), town: "Tūrangi")
        #expect(CarPlayMapContent.map(moved).title == "Working out what is near")

        moved.map.around = .init(needs: [.sleep: [hit(park)]], sights: [hit(falls)])
        let map = CarPlayMapContent.map(moved)
        #expect(map.title == "Around Tūrangi")
        #expect(map.pins.map(\.title) == ["Taupō Holiday Park", "Huka Falls"])
        #expect(map.pins[1].subtitle == "Waterfall, \(distance(to: falls))")
        #expect(map.pins[1].summary == "11 m drop")

        moved.map.anchor?.town = nil
        #expect(CarPlayMapContent.map(moved).title == "Around here")
    }

    // MARK: Following

    let pins = [Coordinate(lat: -38.66, lon: 176.08), Coordinate(lat: -38.70, lon: 176.09), Coordinate(lat: -38.68, lon: 176.04)]

    @Test func `The template framing its own pins moves nothing`() {
        let framed = CarPlayMapRegion(center: Coordinate(lat: -38.68, lon: 176.065), latitudeDelta: 0.06, longitudeDelta: 0.07)
        #expect(CarPlayMapContent.anchor(after: framed, current: nil, pins: pins, van: origin) == nil)
        let anchor = Coordinate(lat: -38.67, lon: 176.07)
        #expect(CarPlayMapContent.anchor(after: framed, current: anchor, pins: pins, van: origin) == anchor)
    }

    @Test func `Moved off the van, the pins rank from the middle of the map`() {
        let south = CarPlayMapRegion(center: Coordinate(lat: -38.99, lon: 175.81), latitudeDelta: 0.1, longitudeDelta: 0.1)
        #expect(CarPlayMapContent.anchor(after: south, current: nil, pins: pins, van: origin) == south.center)
    }

    @Test func `With the van back in view, the pins follow it again`() {
        let anchor = Coordinate(lat: -38.99, lon: 175.81)
        let pinsThere = [Coordinate(lat: -38.98, lon: 175.80), Coordinate(lat: -39.0, lon: 175.82)]
        let wide = CarPlayMapRegion(center: Coordinate(lat: -38.84, lon: 175.95), latitudeDelta: 0.6, longitudeDelta: 0.6)
        #expect(CarPlayMapContent.anchor(after: wide, current: anchor, pins: pinsThere, van: origin) == nil)
    }

    @Test func `A single pin covers the map framed on it`() {
        let one = [Coordinate(lat: -38.66, lon: 176.08)]
        #expect(CarPlayMapContent.covers(one, Coordinate(lat: -38.665, lon: 176.085)))
        #expect(!CarPlayMapContent.covers(one, Coordinate(lat: -38.75, lon: 176.08)))
        #expect(!CarPlayMapContent.covers([], origin))
    }

    @Test func `Regions see across the dateline`() {
        let chathams = CarPlayMapRegion(center: Coordinate(lat: -44.0, lon: 179.9), latitudeDelta: 1, longitudeDelta: 1)
        #expect(chathams.contains(Coordinate(lat: -44.0, lon: -179.8)))
        #expect(!chathams.contains(Coordinate(lat: -44.0, lon: 178.0)))
    }
}

import Foundation
import SallyCore
import Testing
@testable import Sally

/// Today's ideas and Tonight on the car's screen, and Find's things to see by kind.
@MainActor
struct CarPlayTodayTests {
    // 2 pm on a Tuesday in Taupō (NZDT, UTC+13).
    let now = ISO8601DateFormatter().date(from: "2026-12-15T01:00:00Z")!
    let origin = Coordinate(lat: -38.6857, lon: 176.0702)
    let limits = CarPlayLimits(maxItems: 24, maxSections: 6)

    let falls = Place(
        id: "osm:falls", kind: .waterfall, name: "Huka Falls", lat: -38.65, lon: 176.09,
        sight: SightInfo(notability: 80, heightMeters: 11), source: .osm
    )
    let lookout = Place(id: "osm:lookout", kind: .viewpoint, name: "Huka Falls Lookout", lat: -38.649, lon: 176.091, source: .osm)
    let camp = Place(
        id: "osm:camp", kind: .camp, name: "Reids Farm", lat: -38.66, lon: 176.08,
        camp: CampInfo(type: .freedom, fee: .free, selfContainedOnly: false, maxStayNights: 2), source: .council
    )
    let gym = Place(
        id: "snap:1", kind: .gym, name: "Snap Fitness Taupō", brand: "Snap Fitness", lat: -38.69, lon: 176.07,
        hours: "24/7", gym: GymInfo(chain: .snap, access24h: true), source: .snap
    )

    func step(_ place: Place, role: DayIdea.Step.Role, detail: String? = nil, advisory: String? = nil) -> DayIdea.Step {
        DayIdea.Step(
            role: role, name: place.name, detail: detail, advisory: advisory, placeID: place.id,
            coordinate: place.coordinate, kind: place.kind, distanceFromHeroMeters: 0
        )
    }

    func idea(_ place: Place, occasion: DayIdea.Occasion = .today, kindLabel: String, steps: [DayIdea.Step], list: String? = nil) -> DayIdea {
        DayIdea(
            id: "\(occasion.rawValue):\(place.id)", occasion: occasion,
            hero: DayIdea.Hero(id: "place:\(place.id)", name: place.name, coordinate: place.coordinate, placeID: place.id, kind: place.kind),
            posterTitle: place.name, kindLabel: kindLabel, tagline: "", driveMinutes: 10, distanceMeters: 4_200,
            steps: steps, listNote: list.map { "On your \($0) list" }, listName: list
        )
    }

    var fallsIdea: DayIdea {
        idea(falls, kindLabel: "Waterfall", steps: [
            step(falls, role: .main, detail: "Waterfall, 11 m drop"),
            step(camp, role: .sleep, detail: "Free", advisory: Place.checkSignsAdvisory),
        ], list: "Want to go")
    }

    func input(ideas: [DayIdea] = [], sun: SunTimes? = nil) -> CarPlayInput {
        var input = CarPlayInput(status: .ready, now: now, origin: origin)
        input.area = .near("Taupō")
        input.answers = [.shower: [PlaceHit(place: gym, distanceMeters: 1_850)]]
        input.ideas.ideas = ideas
        input.ideas.places = Dictionary(uniqueKeysWithValues: [falls, lookout, camp].map { ($0.id, $0) })
        input.sun = sun
        return input
    }

    var sun: SunTimes {
        SunTimes(
            sunrise: now.addingTimeInterval(-8 * 3600), sunset: now.addingTimeInterval(6 * 3600 + 47 * 60),
            dusk: now.addingTimeInterval(7 * 3600 + 20 * 60)
        )
    }

    // MARK: Ideas

    @Test func `Today shows the answers, then the day's ideas, then Tonight`() throws {
        let list = CarPlayContent.today(input(ideas: [fallsIdea], sun: sun), limits: limits)
        #expect(list.sections.map(\.header) == ["Near Taupō", "What today could be", "Tonight"])
        #expect(list.sections[0].items.count == Essential.allCases.count)

        let row = try #require(list.sections[1].items.first)
        #expect(row.text == "Huka Falls")
        let detail = try #require(row.detail)
        #expect(detail.hasPrefix("Waterfall, about "))
        #expect(detail.hasSuffix(" min away, Want to go"))
        #expect(row.artwork == .spot(symbol: falls.discoverySymbol))
        guard case .go(let destination) = row.action else {
            Issue.record("An idea should start directions")
            return
        }
        #expect(destination.place == falls)
    }

    @Test func `An idea uses Maps' drive time when there is one, and the photo when there is one`() throws {
        var timed = input(ideas: [fallsIdea])
        timed.ideas.driveMinutes = ["osm:falls": 12]
        timed.photoIDs = ["osm:falls"]
        let row = try #require(CarPlayContent.today(timed, limits: limits).sections[1].items.first)
        #expect(row.detail == "Waterfall, 12 min drive, Want to go")
        #expect(row.artwork == .photo(placeID: "osm:falls", symbol: falls.discoverySymbol))
    }

    @Test func `Tonight is where the lead idea sleeps, with the legal line, on a sunlight spot`() throws {
        let tonight = try #require(CarPlayContent.today(input(ideas: [fallsIdea], sun: sun), limits: limits).sections.last)
        #expect(tonight.header == "Tonight")
        #expect(tonight.items.map(\.text) == ["Reids Farm", "Dark in 7 h 20 min"])
        let camp = tonight.items[0]
        #expect(camp.artwork == .lamp(symbol: self.camp.symbolName))
        #expect(camp.detail?.hasSuffix(", free, check the signs on site") == true)
        #expect(camp.action == .go(.place(self.camp, distanceMeters: Geo.distance(origin, self.camp.coordinate))))
        #expect(tonight.items[1].action == .category(.sleep))
        #expect(tonight.items[1].showsDisclosure)
    }

    @Test func `Late in the day the camp idea moves to Tonight and is not shown twice`() {
        let campIdea = idea(camp, occasion: .tonight, kindLabel: "Freedom camping", steps: [
            step(camp, role: .main, detail: "Free", advisory: Place.checkSignsAdvisory),
        ])
        let evening = idea(lookout, occasion: .thisEvening, kindLabel: "Lookout", steps: [step(lookout, role: .main)])
        let list = CarPlayContent.today(input(ideas: [campIdea, evening], sun: sun), limits: limits)
        #expect(list.sections.map(\.header) == ["Near Taupō", "This evening", "Tonight"])
        #expect(list.sections[1].items.map(\.text) == ["Huka Falls Lookout"])
        #expect(list.sections[2].items.first?.text == "Reids Farm")
        #expect(list.sections.flatMap(\.items).filter { $0.text == "Reids Farm" }.count == 1)
    }

    @Test func `Today fits in a dozen rows, so a car that cuts lists keeps all of it`() {
        let many = (0..<8).map { index in
            idea(falls, kindLabel: "Waterfall", steps: [step(falls, role: .main)]).with(id: "idea\(index)")
        }
        var full = input(ideas: [fallsIdea] + many, sun: sun)
        full.answers = Dictionary(uniqueKeysWithValues: Essential.allCases.map { ($0, [PlaceHit(place: gym, distanceMeters: 100)]) })
        let list = CarPlayContent.today(full, limits: limits)
        #expect(list.itemCount <= CarPlayLimits.drivingCap)
        #expect(list.sections.last?.header == "Tonight")
    }

    @Test func `Without ideas Today still answers and tells the light`() {
        let list = CarPlayContent.today(input(sun: sun), limits: limits)
        #expect(list.sections.map(\.header) == ["Near Taupō", "Tonight"])
        #expect(list.sections[1].items.map(\.text) == ["Dark in 7 h 20 min"])
    }

    @Test(arguments: [
        (4_300.0, false, Int?.none, String?.none, "about"),
        (4_300.0, false, 12, nil, "12 min drive"),
        (250.0, false, nil, nil, "right here"),
        (250.0, false, nil, "Wānaka", "in Wānaka"),
        (12_400.0, true, nil, nil, "roughly 12 km away"),
        (40_000.0, false, nil, "Wānaka", "from Wānaka"),
    ])
    func `Drive words match the phone's poster line`(meters: Double, approximate: Bool, exact: Int?, town: String?, expected: String) {
        let words = CarPlayContent.driveWords(meters: meters, isApproximate: approximate, exactMinutes: exact, planningTown: town)
        #expect(words.contains(expected))
    }

    @Test func `The car's estimate goes round the harbour, as the phone's does`() throws {
        let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
        let baringHead = Coordinate(lat: -41.4120, lon: 174.8710)
        let road = try #require(Landmass.drivingMinutes(from: wellington, to: baringHead))
        let words = CarPlayContent.driveWords(
            meters: Geo.distance(wellington, baringHead), isApproximate: false, exactMinutes: nil, roadMinutes: road, planningTown: nil
        )
        #expect(road >= 35)
        #expect(words == "about \(Format.span(minutes: Format.roundedDriveMinutes(road))) away")
    }

    @Test func `Tonight never loses the legal line to a long list of rules`() throws {
        let strict = Place(
            id: "osm:strict", kind: .camp, name: "Hipapatua", lat: -38.66, lon: 176.08,
            camp: CampInfo(type: .freedom, fee: .free, selfContainedOnly: true), source: .council
        )
        var ready = input(ideas: [idea(falls, kindLabel: "Waterfall", steps: [
            step(falls, role: .main),
            step(strict, role: .sleep, detail: "Free, self-contained only", advisory: Place.checkSignsAdvisory),
        ])], sun: sun)
        ready.ideas.places[strict.id] = strict
        let detail = try #require(CarPlayContent.today(ready, limits: limits).sections.last?.items.first?.detail)
        #expect(detail.hasSuffix(", free, check the signs on site"))
        #expect(detail.count <= 45)
    }

    @Test func `A saved pin says its list once and nothing twice`() {
        let pin = idea(falls, kindLabel: DayIdea.savedPlaceLabel, steps: [], list: "Want to go")
        #expect(CarPlayContent.ideaDetail(pin, drive: "roughly 11 km away") == "Roughly 11 km away, Want to go")
    }

    // MARK: Things to see

    @Test func `Things to see in the car are only places a road goes to`() async {
        let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
        func walk(_ id: String, _ lat: Double, _ lon: Double) -> Place {
            Place(id: id, kind: .walk, name: id, lat: lat, lon: lon, sight: SightInfo(notability: 60), source: .doc)
        }
        // An island in the harbour, and a hill behind the city.
        let catalog = PlaceCatalog(places: [walk("island", -41.2580, 174.8650), walk("hill", -41.2700, 174.7500)])
        let walks = await CarPlaySights.make(catalog: catalog, origin: wellington).first { $0.kind == .walk }
        #expect(walks?.hits.map(\.place.id) == ["hill"])
    }

    @Test func `Find adds things to see by kind after the categories`() throws {
        var ready = input()
        ready.sights = [
            CarPlayInput.Sights(kind: .waterfall, reach: .hour, hits: [PlaceHit(place: falls, distanceMeters: 4_200)]),
            CarPlayInput.Sights(kind: .viewpoint, reach: .further, hits: [PlaceHit(place: lookout, distanceMeters: 4_300)]),
        ]
        let list = CarPlayContent.find(ready, limits: limits)
        #expect(list.sections.map(\.header) == [nil, "Top-ups", "Things to see"])
        let see = list.sections[2].items
        #expect(see.map(\.text) == ["Waterfalls", "Viewpoints"])
        #expect(see[0].detail == "Huka Falls, 4.2 km")
        #expect(see[0].action == .sights(.waterfall))
        #expect(see.allSatisfy { $0.showsDisclosure })
        // Every need comes before any sight, so a list cut to 12 keeps them all.
        let needs = PlaceCategory.allCases.count
        #expect(Array(list.sections.flatMap(\.items).prefix(needs)).allSatisfy {
            if case .category = $0.action { true } else { false }
        })
    }

    @Test func `A kind's list is best first and says how far it looked`() throws {
        var ready = input()
        ready.photoIDs = ["osm:falls"]
        ready.sights = [CarPlayInput.Sights(kind: .waterfall, reach: .hour, hits: [PlaceHit(place: falls, distanceMeters: 4_200)])]
        let list = CarPlayContent.sights(.waterfall, ready, limits: limits)
        #expect(list.sections.first?.header == "Best first, within about an hour's drive")
        let row = try #require(list.sections.first?.items.first)
        #expect(row.text == "Huka Falls")
        #expect(row.detail == "4.2 km, 11 m drop")
        #expect(row.artwork == .photo(placeID: "osm:falls", symbol: falls.discoverySymbol))
        #expect(row.action == .go(.place(falls, distanceMeters: 4_200)))

        #expect(CarPlayContent.sights(.beach, ready, limits: limits).emptyTitle == Essential.nothingNearby)
        #expect(CarPlayContent.sights(.waterfall, input(), limits: limits).showsSpinnerWhileEmpty)
    }

    @Test func `Nothing on Today or Find contains an em dash`() {
        var full = input(ideas: [fallsIdea], sun: sun)
        full.sights = [CarPlayInput.Sights(kind: .waterfall, reach: .hour, hits: [PlaceHit(place: falls, distanceMeters: 4_200)])]
        let lists = [
            CarPlayContent.today(full, limits: limits),
            CarPlayContent.find(full, limits: limits),
            CarPlayContent.sights(.waterfall, full, limits: limits),
        ]
        let words = lists.flatMap { list in
            list.sections.flatMap { [$0.header] + $0.items.flatMap { [$0.text, $0.detail] } }
        }.compactMap { $0 }
        #expect(!words.isEmpty)
        #expect(words.allSatisfy { !$0.contains("\u{2014}") })
    }
}

private extension DayIdea {
    func with(id: String) -> DayIdea {
        var copy = self
        copy.id = id
        return copy
    }
}

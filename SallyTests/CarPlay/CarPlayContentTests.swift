import Foundation
import SallyCore
import Testing
@testable import Sally

/// The CarPlay screens as plain values: what each list says, in which order, and what
/// choosing a row does. Template code is a thin layer over these builders.
@MainActor
struct CarPlayContentTests {
    // 2 pm on a Tuesday in Taupō (NZDT, UTC+13).
    let now = ISO8601DateFormatter().date(from: "2026-12-15T01:00:00Z")!
    let origin = Coordinate(lat: -38.6857, lon: 176.0702)
    let limits = CarPlayLimits(maxItems: 24, maxSections: 6)

    let gym = Place(
        id: "snap:1", kind: .gym, name: "Snap Fitness Taupō", brand: "Snap Fitness", lat: -38.69, lon: 176.07,
        hours: "24/7", gym: GymInfo(chain: .snap, access24h: true), source: .snap
    )
    let camp = Place(
        id: "osm:camp", kind: .camp, name: "Reids Farm", lat: -38.66, lon: 176.08,
        camp: CampInfo(type: .freedom, fee: .free, selfContainedOnly: false, maxStayNights: 2), source: .council
    )
    let supermarket = Place(
        id: "osm:pak", kind: .supermarket, name: "PAK'nSAVE Taupō", brand: "PAK'nSAVE", lat: -38.69, lon: 176.08,
        address: "26 Ruapehu Street", locality: "Taupō", hours: "Mo-Su 07:00-22:00", source: .osm
    )
    let station = Place(
        id: "osm:gull", kind: .fuel, name: "Gull Taupō", brand: "Gull", lat: -38.70, lon: 176.09,
        fuel: FuelInfo(diesel: true, tier: .discount), source: .osm
    )
    let toilet = Place(id: "osm:loo", kind: .toilet, name: "Public toilets", lat: -38.68, lon: 176.07, source: .osm)

    func input(status: CarPlayInput.Status = .ready, sun: SunTimes? = nil) -> CarPlayInput {
        var input = CarPlayInput(status: status, now: now, origin: origin)
        input.area = .near("Taupō")
        input.answers = [
            .shower: [PlaceHit(place: gym, distanceMeters: 1_850)],
            .sleep: [PlaceHit(place: camp, distanceMeters: 4_200)],
            .food: [PlaceHit(place: supermarket, distanceMeters: 2_100)],
            .diesel: [],
        ]
        input.topUps = [.toilet: [PlaceHit(place: toilet, distanceMeters: 640)]]
        input.sun = sun
        return input
    }

    // MARK: Now

    @Test func `Now lists the four answers with the phone's words`() {
        let list = CarPlayContent.now(input(), limits: limits)
        let answers = list.sections[0]
        #expect(answers.header == "Near Taupō")
        #expect(answers.items.map(\.text) == ["Snap Fitness Taupō", "Reids Farm", "PAK'nSAVE Taupō", "Diesel"])
        #expect(answers.items.map(\.detail) == [
            "Shower, 1.9 km, open 24 hours",
            "Sleep, 4.2 km, free",
            "Food, 2.1 km, open until 10 pm",
            "Nothing nearby",
        ])
        #expect(answers.items.map(\.artwork) == Essential.allCases.map { .serviceTile(symbol: $0.symbolName) })
        #expect(answers.items[0].action == .go(.place(gym, distanceMeters: 1_850)))
        #expect(!answers.items[3].isEnabled)
    }

    @Test func `Now says when the phone is planning around a town`() {
        var planning = input()
        planning.area = .planning("Wānaka")
        #expect(CarPlayContent.now(planning, limits: limits).sections[0].header == "Planning around Wānaka")
    }

    @Test func `Now says when it is measuring from the last known position`() {
        var stale = input()
        stale.area = .lastKnown("Taupō")
        #expect(CarPlayContent.now(stale, limits: limits).sections[0].header == "Last known, near Taupō")
    }

    @Test func `Tonight follows the phone's Tonight card and opens Sleep`() {
        let sun = SunTimes(
            sunrise: now.addingTimeInterval(-8 * 3600), sunset: now.addingTimeInterval(6 * 3600 + 47 * 60),
            dusk: now.addingTimeInterval(7 * 3600 + 20 * 60)
        )
        let list = CarPlayContent.now(input(sun: sun), limits: limits)
        let tonight = try! #require(list.sections.last)
        #expect(tonight.header == "Tonight")
        #expect(tonight.items.first?.text == "Dark in 7 h 20 min")
        #expect(tonight.items.first?.detail == "Sunset \(Format.time(sun.sunset))")
        #expect(tonight.items.first?.action == .category(.sleep))
        #expect(tonight.items.first?.showsDisclosure == true)
    }

    @Test(arguments: [
        (-60.0, "Light at", "Sunrise"),
        (30.0, "Dark in", "Sun is down, dark by"),
        (120.0, "Dark now", "Sunrise tomorrow around"),
    ])
    func `Tonight reads right at every hour`(minutesAfterSunset: Double, headline: String, subline: String) {
        let sunset = now
        let sun = SunTimes(sunrise: sunset.addingTimeInterval(-14 * 3600), sunset: sunset, dusk: sunset.addingTimeInterval(45 * 60))
        let moment = minutesAfterSunset < 0 ? sun.sunrise.addingTimeInterval(minutesAfterSunset * 60) : sunset.addingTimeInterval(minutesAfterSunset * 60)
        let words = TonightWords(sun, now: moment)
        #expect(words.headline.hasPrefix(headline))
        #expect(words.subline.hasPrefix(subline))
    }

    @Test(arguments: [
        (CarPlayInput.Status.readingData, "Reading the signs", true),
        (.findingLocation, "Finding where you are", true),
        (.needsPermission, "Open Sally on your iPhone", false),
        (.noFix, "No location yet", false),
        (.locationOff, "Location is off for Sally", false),
        (.dataMissing, "Places are missing", false),
    ])
    func `Lists say why they are empty`(status: CarPlayInput.Status, title: String, spinner: Bool) {
        for list in [
            CarPlayContent.now(input(status: status), limits: limits),
            CarPlayContent.saved(input(status: status), limits: limits),
            CarPlayContent.category(.food, input(status: status), limits: limits),
        ] {
            #expect(list.sections.isEmpty)
            #expect(list.emptyTitle == title)
            #expect(list.showsSpinnerWhileEmpty == spinner)
        }
    }

    @Test func `Empty states never ask for the phone`() {
        let statuses: [CarPlayInput.Status] = [.readingData, .findingLocation, .locationOff, .dataMissing]
        for status in statuses {
            let list = CarPlayContent.statusList(status)
            let words = [list.emptyTitle, list.emptySubtitle].compactMap { $0 }.joined(separator: " ").lowercased()
            #expect(!words.contains("iphone"))
            #expect(!words.contains("phone"))
            #expect(!words.contains("settings"))
        }
    }

    // MARK: Saved

    @Test func `Saved is nearest first and approximate pins read about`() {
        var input = input()
        let pin = SavedPin(
            key: "ftid:1", name: "Huka Falls", coordinate: Coordinate(lat: -38.65, lon: 176.09),
            listNames: ["Want to go"], source: .googleSavedList, accuracy: .approximate
        )
        input.saved.hits = [
            SavedItemHit(item: SavedItem(place: camp, note: nil), distanceMeters: 4_200),
            SavedItemHit(item: SavedItem(pin: pin), distanceMeters: 3_020),
        ]
        let list = CarPlayContent.saved(input, limits: limits)
        let items = list.sections[0].items
        #expect(items.map(\.text) == ["Reids Farm", "Huka Falls"])
        #expect(items[1].detail == "About 3.0 km, Want to go")
        #expect(items[1].artwork == .serviceTile(symbol: SavedItem(pin: pin).symbol))
        if case .go(let destination) = items[1].action {
            #expect(destination.isApproximate)
        } else {
            Issue.record("A saved pin with a position should start directions")
        }
    }

    @Test func `Saved says what is near enough when nothing is`() {
        var input = input()
        let none = CarPlayContent.saved(input, limits: limits)
        #expect(none.emptyTitle == "Nothing saved yet")

        input.saved.nearestBeyond = 120_400
        let far = CarPlayContent.saved(input, limits: limits)
        #expect(far.emptyTitle == "Nothing saved within 50 km")
        #expect(far.emptySubtitle == "The nearest is 120 km away.")
    }

    @Test func `Saved stops at a dozen`() {
        var input = input()
        input.saved.hits = (0..<40).map { SavedItemHit(item: SavedItem(place: toilet, note: nil), distanceMeters: Double($0) * 100) }
        #expect(CarPlayContent.saved(input, limits: limits).itemCount == CarPlayLimits.drivingCap)
    }

    // MARK: Find

    @Test func `Find lists the essentials then the top-ups`() {
        let list = CarPlayContent.find(input(), limits: limits)
        #expect(list.sections.map(\.header) == [nil, "Top-ups"])
        #expect(list.sections.flatMap(\.items).map(\.text) == PlaceCategory.allCases.map(\.title))
        #expect(list.sections[0].items[0].detail == "Snap Fitness Taupō, 1.9 km")
        #expect(list.sections[0].items[3].detail == "Nothing nearby")
        #expect(list.sections[1].items[0].detail == "Public toilets, 650 m")
        #expect(list.sections.flatMap(\.items).allSatisfy { $0.showsDisclosure && $0.isEnabled })
    }

    @Test(arguments: [
        (false, true, false, CarPlayInput.Status.needsPermission),
        (false, false, false, .findingLocation),
        (false, false, true, .noFix),
        (true, true, true, .locationOff),
    ])
    func `Waiting says why, and never spins on a question only the phone can answer`(
        blocked: Bool, awaitingPermission: Bool, waitedLong: Bool, expected: CarPlayInput.Status
    ) {
        let status = CarPlayInput.Status.waiting(isBlocked: blocked, awaitingPermission: awaitingPermission, waitedLong: waitedLong)
        #expect(status == expected)
        let list = CarPlayContent.statusList(status)
        #expect(list.showsSpinnerWhileEmpty == (status == .findingLocation))
        #expect(list.emptySubtitle != nil || status == .findingLocation)
    }

    @Test func `The permission state points at the phone`() {
        let list = CarPlayContent.now(input(status: .needsPermission), limits: limits)
        #expect(list.emptyTitle == "Open Sally on your iPhone")
        #expect(list.emptySubtitle == "Allow location there, then Sally shows what is nearest.")
        #expect(!list.showsSpinnerWhileEmpty)
    }

    @Test func `Find still offers categories before there is a location`() {
        for status in [CarPlayInput.Status.needsPermission, .findingLocation, .noFix, .locationOff] {
            let list = CarPlayContent.find(input(status: status), limits: limits)
            #expect(list.itemCount == PlaceCategory.allCases.count)
            #expect(list.sections.flatMap(\.items).allSatisfy { $0.detail == nil && $0.showsDisclosure })
        }
    }

    @Test func `A category list says how it is ordered`() {
        let sleep = CarPlayContent.category(.sleep, input(), limits: limits)
        #expect(sleep.sections[0].header == "Free first, then nearest")
        #expect(sleep.sections[0].items[0].detail == "4.2 km, free")

        let toilets = CarPlayContent.category(.toilet, input(), limits: limits)
        #expect(toilets.sections[0].header == "Nearest first")
        #expect(toilets.sections[0].items[0].detail == "650 m")

        let diesel = CarPlayContent.category(.diesel, input(), limits: limits)
        #expect(diesel.sections.isEmpty)
        #expect(diesel.emptyTitle == "Nothing nearby")
    }

    // MARK: Limits and updates

    @Test func `Lists respect the car's limits across sections`() {
        let item = CarPlayItem(text: "A")
        let list = CarPlayList(sections: [
            CarPlaySection(header: "One", items: Array(repeating: item, count: 3)),
            CarPlaySection(header: "Two", items: Array(repeating: item, count: 3)),
            CarPlaySection(header: "Three", items: [item]),
        ])
        let trimmed = list.limited(to: CarPlayLimits(maxItems: 4, maxSections: 2))
        #expect(trimmed.sections.map(\.header) == ["One", "Two"])
        #expect(trimmed.sections.map(\.items.count) == [3, 1])
        #expect(list.limited(to: CarPlayLimits(maxItems: 3, maxSections: 5)).sections.count == 1)
    }

    @Test func `Moving keeps the shape so rows update in place`() {
        var moved = input()
        moved.answers[.shower] = [PlaceHit(place: gym, distanceMeters: 1_200)]
        let before = CarPlayContent.now(input(), limits: limits)
        let after = CarPlayContent.now(moved, limits: limits)
        #expect(before != after)
        #expect(before.hasSameShape(as: after))

        var elsewhere = moved
        elsewhere.area = .near("Tūrangi")
        #expect(!before.hasSameShape(as: CarPlayContent.now(elsewhere, limits: limits)))
    }

    @Test func `Discover mirrors the phone's board, then more of each kind`() throws {
        let falls = Place(id: "osm:falls", kind: .waterfall, name: "Huka Falls", lat: -38.65, lon: 176.09, source: .osm)
        let pool = Place(id: "osm:pool", kind: .hotPool, name: "Otumuheke Stream", lat: -38.66, lon: 176.08, source: .osm)
        var ready = input()
        ready.discover = CarPlayInput.Discover(
            board: [DiscoverPick(hit: PlaceHit(place: falls, distanceMeters: 4_200), listNote: "On your Want to go list")],
            sections: [(header: "Hot pools", picks: [DiscoverPick(hit: PlaceHit(place: pool, distanceMeters: 3_100))])]
        )
        let list = CarPlayContent.discover(ready, limits: limits)
        #expect(list.sections.map(\.header) == ["Worth a stop", "Hot pools"])
        let row = try #require(list.sections.first?.items.first)
        #expect(row.text == "Huka Falls")
        #expect(row.detail == "Waterfall, 4.2 km, on your Want to go list")
        #expect(row.artwork == .scenicTile(symbol: falls.discoverySymbol))
        #expect(row.action == .go(.place(falls, distanceMeters: 4_200)))

        var empty = input()
        empty.discover = CarPlayInput.Discover()
        #expect(CarPlayContent.discover(empty, limits: limits).emptyTitle == "Nothing to see within 25 km")
        #expect(CarPlayContent.discover(input(), limits: limits).emptyTitle == CarPlayContent.statusList(.readingData).emptyTitle)
        #expect(CarPlayContent.discover(input(status: .noFix), limits: limits).emptyTitle == "No location yet")
    }

    @Test func `Scenic places keep brown tiles and services blue`() {
        let falls = Place(id: "osm:falls", kind: .waterfall, name: "Huka Falls", lat: -38.65, lon: 176.09, source: .osm)
        #expect(CarPlayArtwork.tile(for: falls) == .scenicTile(symbol: falls.discoverySymbol))
        #expect(CarPlayArtwork.tile(for: gym) == .serviceTile(symbol: gym.symbolName))
    }

    @Test func `Tabs keep Now first when the car allows fewer`() {
        #expect(CarPlayTab.shown(maximum: 4) == [.now, .discover, .saved, .find])
        #expect(CarPlayTab.shown(maximum: 3) == [.now, .saved, .find])
        #expect(CarPlayTab.shown(maximum: 2) == [.now, .saved])
        #expect(CarPlayTab.shown(maximum: 0) == [.now])
    }

    // MARK: Details and directions

    @Test func `Camp details carry the rules and the legal line`() {
        let details = CarPlayContent.details(.place(camp, distanceMeters: 4_200), origin: origin, now: now)
        #expect(details.title == "Reids Farm")
        #expect(details.rows.first?.title == "Distance")
        #expect(details.rows.contains(.init(title: "Cost", detail: "Free")))
        #expect(details.rows.contains(.init(title: "Rules", detail: "Max 2 nights, \(Place.checkSignsAdvisory)")))
        #expect(details.canGo)
    }

    @Test func `Diesel details show a logged price only with its age`() {
        let logged = (centsPerLitre: 189.9, loggedAt: now.addingTimeInterval(-3 * 86_400))
        let details = CarPlayContent.details(.place(station, distanceMeters: 3_000), origin: origin, now: now, loggedDiesel: logged)
        #expect(details.rows.contains(.init(title: "Brand", detail: "Gull, discount brand")))
        #expect(details.rows.contains(.init(title: "Diesel", detail: "Sells diesel")))
        #expect(details.rows.contains(.init(title: "Your last price", detail: "189.9c, logged 3 days ago")))
    }

    @Test func `Directions drive to exact places and search near approximate pins`() throws {
        let exact = CarPlayDestination.place(supermarket, distanceMeters: 2_100)
        #expect(exact.route(in: .apple) == .appleMaps(
            supermarket.coordinate, name: "PAK'nSAVE Taupō", fallback: URL(string: "maps://?daddr=-38.69,176.08&dirflg=d")!
        ))

        let pin = SavedPin(
            key: "ftid:2", name: "Craters of the Moon", coordinate: Coordinate(lat: -38.65, lon: 176.06),
            source: .googleSavedList, accuracy: .approximate
        )
        let approximate = CarPlayDestination.saved(SavedItem(pin: pin), distanceMeters: 5_000)
        guard case .url(let url) = try #require(approximate.route(in: .apple)) else {
            Issue.record("An approximate pin should search by name")
            return
        }
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.scheme == "maps")
        #expect(query.contains(URLQueryItem(name: "q", value: "Craters of the Moon")))
        #expect(query.contains(URLQueryItem(name: "sll", value: "-38.65,176.06")))
    }

    @Test(arguments: [
        ("Open 24 hours", "open 24 hours"),
        ("Holiday park", "holiday park"),
        ("DOC, $15", "DOC, $15"),
        ("NZMCA, members", "NZMCA, members"),
        ("Free", "free"),
        ("", ""),
    ])
    func `A fragment after a comma is lower-cased unless it leads with an acronym`(text: String, expected: String) {
        #expect(CarPlayContent.lowercasedLead(text) == expected)
    }

    @Test func `A sight reached through Saved says what it is`() {
        let falls = Place(id: "osm:falls", kind: .waterfall, name: "Huka Falls", lat: -38.65, lon: 176.09, source: .osm)
        #expect(CarPlayContent.qualifier(for: falls, now: now) == PlaceKind.waterfall.displayName)
        let details = CarPlayContent.details(.place(falls, distanceMeters: 4_000), origin: origin, now: now)
        #expect(details.rows.contains { $0.title == "What it is" })
        #expect(details.canGo)
    }

    @Test func `Nothing CarPlay says contains an em dash`() {
        let lists = [
            CarPlayContent.now(input(), limits: limits),
            CarPlayContent.find(input(), limits: limits),
            CarPlayContent.saved(input(), limits: limits),
        ] + PlaceCategory.allCases.map { CarPlayContent.category($0, input(), limits: limits) }
        let words = lists.flatMap { list in
            list.sections.flatMap { [$0.header] + $0.items.flatMap { [$0.text, $0.detail] } } + [list.emptyTitle, list.emptySubtitle]
        }.compactMap { $0 }
        #expect(!words.isEmpty)
        #expect(words.allSatisfy { !$0.contains("\u{2014}") })
    }
}

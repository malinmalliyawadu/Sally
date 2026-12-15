import Foundation
import Testing
@testable import SallyCore

/// Day ideas against the dataset the app ships (App/Resources), at real places and times.
@Suite("Day ideas")
struct DayIdeasTests {
    static let taupo = Coordinate(lat: -38.6857, lon: 176.0702)
    static let queenstown = Coordinate(lat: -45.0312, lon: 168.6626)
    static let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
    static let bluff = Coordinate(lat: -46.6000, lon: 168.3420)
    static let franzJosef = Coordinate(lat: -43.389, lon: 170.183)
    static let turangi = Coordinate(lat: -38.99, lon: 175.81)

    static let origins: [Coordinate] = [
        taupo, queenstown, wellington, bluff, franzJosef, turangi,
        Coordinate(lat: -36.8485, lon: 174.7633),  // Auckland
        Coordinate(lat: -44.6717, lon: 167.9256),  // Milford Sound
        Coordinate(lat: -42.1080, lon: 171.3370),  // Punakaiki
        Coordinate(lat: -34.4285, lon: 172.6806),  // Cape Reinga
        Coordinate(lat: -39.2870, lon: 175.7480),  // Desert Road
        Coordinate(lat: -43.9056, lon: 171.7466),  // Ashburton
    ]

    static let moments: [Date] = [
        nz(2026, 12, 16, 7), nz(2026, 12, 16, 13), nz(2026, 12, 16, 18, 30), nz(2026, 12, 16, 22),
        nz(2026, 7, 15, 7), nz(2026, 7, 15, 13), nz(2026, 7, 15, 18, 30), nz(2026, 7, 15, 22),
    ]

    func ideas(_ origin: Coordinate, _ now: Date, limit: Int = 5, saved: [SavedSpot] = [],
               visited: Set<String> = [], recent: [String: Int] = [:], weather: DayWeather? = nil,
               photos: Set<String> = []) -> [DayIdea] {
        DayIdeas.ideas(from: .init(
            catalog: ShippedData.catalog, origin: origin, now: now, saved: saved, visited: visited,
            recentlyShown: recent, weather: weather, towns: ShippedData.towns, photoIDs: photos
        ), limit: limit)
    }

    static let christchurch = Coordinate(lat: -43.5321, lon: 172.6362)
    static let auckland = Coordinate(lat: -36.8485, lon: 174.7633)
    static let greymouth = Coordinate(lat: -42.4499, lon: 171.2077)
    /// Near places of mourning and non-outings in the data: Pike River, Brunner, Cave Creek,
    /// the Kaimai crash site, rugby unions, Ōtautahi.
    static let somberOrigins: [Coordinate] = [
        greymouth, christchurch, auckland, wellington,
        Coordinate(lat: -43.9056, lon: 171.7466),  // Ashburton
        Coordinate(lat: -37.6878, lon: 176.1651),  // Tauranga
        Coordinate(lat: -42.1080, lon: 171.3370),  // Punakaiki
        Coordinate(lat: -41.0360, lon: 175.4590),  // Featherston
    ]

    // MARK: The clock

    @Test func `occasion follows the clock and the light`() throws {
        // Taupō, 16 December: sunset 8:36 pm, dark about 9:05 pm.
        #expect(ideas(Self.taupo, nz(2026, 12, 16, 9)).allSatisfy { $0.occasion == .today })
        #expect(ideas(Self.taupo, nz(2026, 12, 16, 18)).allSatisfy { $0.occasion == .thisEvening })
        let dusk = ideas(Self.taupo, nz(2026, 12, 16, 19, 30))
        #expect(dusk.first?.occasion == .tonight)
        #expect(dusk.first?.hero.kind == .camp)
        #expect(dusk.dropFirst().allSatisfy { $0.occasion == .thisEvening || $0.occasion == .tomorrow })
        let night = ideas(Self.taupo, nz(2026, 12, 16, 22))
        #expect(night.first?.occasion == .tonight)
        #expect(night.count == 5)
        #expect(night.dropFirst().allSatisfy { $0.occasion == .tomorrow })
        // In July it is dark by 6 pm.
        #expect(ideas(Self.taupo, nz(2026, 7, 15, 18, 30)).first?.occasion == .tonight)
    }

    @Test func `tonight leads with the camp sleep ranking would choose`() throws {
        let night = try #require(ideas(Self.taupo, nz(2026, 12, 16, 22)).first)
        let best = try #require(ShippedData.catalog.answers(for: .sleep, near: Self.taupo, profile: TravelProfile(), limit: 1).first)
        #expect(night.hero.placeID == best.place.id)
        #expect(night.steps.first?.role == .sleep)
    }

    // MARK: Fitting the light

    @Test func `every walk fits the light that is left, there and back`() throws {
        for origin in Self.origins {
            for now in Self.moments {
                let sun = try #require(Sun.times(on: now, at: origin))
                for idea in ideas(origin, now) {
                    guard let id = idea.hero.placeID, let place = ShippedData.catalog.place(id: id),
                          let walk = place.walkMinutesThereAndBack, let drive = idea.driveMinutes ?? Optional(0) else { continue }
                    let light: Double
                    switch idea.occasion {
                    case .today, .thisEvening:
                        light = sun.dusk.timeIntervalSince(max(now, sun.sunrise)) / 60
                    case .tomorrow, .tonight:
                        let next = try #require(Sun.times(on: now.addingTimeInterval(86_400), at: origin))
                        light = next.dusk.timeIntervalSince(next.sunrise) / 60
                    }
                    #expect(Double(walk + drive) <= light, "\(place.name) at \(now): \(walk) + \(drive) min in \(light) min of light")
                }
            }
        }
    }

    @Test func `multi-day tramps never lead and are framed honestly when they appear`() {
        for origin in Self.origins {
            for now in Self.moments {
                let list = ideas(origin, now)
                for (i, idea) in list.enumerated() {
                    guard let id = idea.hero.placeID, let place = ShippedData.catalog.place(id: id), place.isOvernightWalk else { continue }
                    #expect(i > 0, "\(place.name) leads")
                    #expect(idea.tagline.contains("Walk in a little way and back"))
                }
            }
        }
    }

    @Test func `the Tongariro Alpine Crossing is a morning or tomorrow idea that says how long it takes`() {
        var seen = 0
        for now in [nz(2026, 12, 16, 7), nz(2026, 12, 16, 13), nz(2026, 12, 16, 18, 30), nz(2026, 12, 16, 22)] {
            for idea in ideas(Self.turangi, now) where idea.hero.name == "Tongariro Alpine Crossing" {
                seen += 1
                #expect(idea.occasion == .today && now < nz(2026, 12, 16, 9) || idea.occasion == .tomorrow)
                #expect(idea.tagline.contains("7-9 h"))
            }
        }
        #expect(seen >= 1)
        // Never in July from midday, when there is not the light for it.
        #expect(!ideas(Self.turangi, nz(2026, 7, 15, 13)).contains { $0.hero.name == "Tongariro Alpine Crossing" })
    }

    @Test func `museums do not lead late in the day`() {
        for origin in Self.origins {
            for idea in ideas(origin, nz(2026, 12, 16, 18, 30)) {
                guard let id = idea.hero.placeID, let place = ShippedData.catalog.place(id: id) else { continue }
                #expect(!place.isDaytimeSight, "\(place.name) in the evening")
            }
        }
    }

    // MARK: Roads

    @Test func `ideas stay on the land he can drive`() {
        // From Bluff, nothing on Rakiura; from Wellington, nothing over Cook Strait.
        for now in Self.moments {
            #expect(ideas(Self.bluff, now).allSatisfy { Landmass.of($0.hero.coordinate) == .southIsland })
            #expect(ideas(Self.wellington, now).allSatisfy { Landmass.of($0.hero.coordinate) == .northIsland })
        }
    }

    @Test func `the Alps are driven around, not over`() {
        // Aoraki Mount Cook Village is 35 km from Franz Josef in a straight line and about six
        // hours by road; Milford Sound is about four hours from Queenstown.
        for now in Self.moments {
            #expect(!ideas(Self.franzJosef, now).contains { Landmass.sameDriveArea($0.hero.coordinate, Coordinate(lat: -43.735, lon: 170.096)) })
            #expect(!ideas(Self.queenstown, now).contains { DriveArea.of($0.hero.coordinate) == .milford })
        }
        let legs = Landmass.drivingLegsMeters(from: Self.queenstown, to: Coordinate(lat: -44.6717, lon: 167.9256))
        #expect((legs ?? 0) > 150_000)
    }

    @Test func `nothing out at sea or across the strait`() {
        #expect(ideas(Coordinate(lat: -40.0, lon: 168.0), nz(2026, 12, 16, 9)).isEmpty)
        #expect(ideas(Coordinate(lat: -43.95, lon: -176.56), nz(2026, 12, 16, 9)).isEmpty)
    }

    // MARK: Sleep

    @Test func `the sleep step is near the hero and says what the data says`() throws {
        let banned = ["permitted", "allowed", "legal", "welcome"]
        for origin in Self.origins {
            for now in Self.moments {
                for idea in ideas(origin, now) {
                    guard let sleep = idea.sleepStep else { continue }
                    let place = try #require(sleep.placeID.flatMap(ShippedData.catalog.place(id:)))
                    #expect(place.kind == .camp)
                    #expect(sleep.distanceFromHeroMeters <= 50_000)
                    #expect(Landmass.sameDriveArea(place.coordinate, idea.hero.coordinate))
                    #expect(sleep.advisory == place.campAdvisory)
                    let words = (sleep.detail ?? "").lowercased() + " " + idea.tagline.lowercased()
                    #expect(!banned.contains { words.contains($0) }, "\(words)")
                }
            }
        }
    }

    @Test func `self-contained only camps are offered only to a self-contained van`() {
        for origin in Self.origins {
            for idea in ideas(origin, nz(2026, 12, 16, 22)) {
                for step in idea.steps where step.role == .sleep {
                    let place = step.placeID.flatMap(ShippedData.catalog.place(id:))
                    #expect(place?.camp?.selfContainedOnly != true)
                }
            }
        }
    }

    // MARK: Every day different

    @Test func `parked for a fortnight the lead changes every day`() {
        for origin in [Self.taupo, Self.wellington, Coordinate(lat: -43.9056, lon: 171.7466)] {
            // With the app feeding back what it showed.
            var shown: [String: Date] = [:]
            var leads: [String] = []
            for d in 0..<14 {
                let now = nz(2026, 12, 16 + d, 9)
                let recent = shown.mapValues { Int((now.timeIntervalSince($0) / 86_400).rounded()) }
                let list = ideas(origin, now, limit: 4, recent: recent)
                leads.append(list.first?.hero.id ?? "")
                for idea in list.prefix(3) { shown[idea.hero.id] = now }
            }
            for (a, b) in zip(leads, leads.dropFirst()) { #expect(a != b) }
            #expect(Set(leads).count >= 7, "\(leads)")
            // And without any history, from the date alone.
            var bare: [String] = []
            for d in 0..<14 { bare.append(ideas(origin, nz(2026, 12, 16 + d, 9), limit: 4).first?.hero.id ?? "") }
            for (a, b) in zip(bare, bare.dropFirst()) { #expect(a != b) }
        }
    }

    @Test func `the same context gives the same ideas`() {
        let a = ideas(Self.taupo, nz(2026, 12, 16, 9))
        let b = ideas(Self.taupo, nz(2026, 12, 16, 9))
        #expect(a == b)
        #expect(!a.isEmpty)
        // Stable through the day: the same lead at 10 and at noon. (Before 9 a big alpine day
        // may join the field and take its turn, which is the light talking, not noise.)
        #expect(ideas(Self.taupo, nz(2026, 12, 16, 10)).first?.hero.id == ideas(Self.taupo, nz(2026, 12, 16, 12)).first?.hero.id)
    }

    @Test func `a spread, never the same stop twice`() {
        for origin in Self.origins {
            for now in Self.moments {
                let list = ideas(origin, now)
                // Tonight's camp may sit beside tomorrow's idea; the ideas themselves never repeat a stop.
                let days = list.filter { $0.occasion != .tonight }
                for (i, a) in days.enumerated() {
                    for b in days.dropFirst(i + 1) {
                        #expect(!DayIdeas.isSameStop(a.hero, b.hero), "\(a.hero.name) and \(b.hero.name) \(a.occasion) \(b.occasion)")
                    }
                }
                let nearby = list.flatMap { $0.steps.filter { $0.role == .nearby }.compactMap(\.placeID) }
                #expect(Set(nearby).count == nearby.count)
                #expect(Set(nearby).isDisjoint(with: list.compactMap(\.hero.placeID)))
            }
        }
    }

    @Test func `visited places never appear`() throws {
        let first = try #require(ideas(Self.taupo, nz(2026, 12, 16, 9)).first)
        let id = try #require(first.hero.placeID)
        #expect(!ideas(Self.taupo, nz(2026, 12, 16, 9), visited: [id]).contains { $0.hero.placeID == id })
    }

    @Test func `rain brings hot pools and museums forward`() {
        let dry = ideas(Self.taupo, nz(2026, 12, 16, 9), limit: 6)
        let wet = ideas(Self.taupo, nz(2026, 12, 16, 9), limit: 6, weather: .wet)
        func sheltered(_ list: [DayIdea]) -> Int {
            list.filter { idea in
                guard let place = idea.hero.placeID.flatMap(ShippedData.catalog.place(id:)) else { return false }
                return place.kind == .hotPool || place.isDaytimeSight
            }.count
        }
        #expect(sheltered(wet) >= sheltered(dry))
        #expect(!wet.contains { $0.hero.kind == .viewpoint && $0.distanceMeters > 20_000 })
    }

    // MARK: His lists

    @Test func `his saved places count, with their list`() throws {
        // A pin named like a dataset place close by is that place; a pin with nothing matching
        // stands on its own, approximate flag and all.
        let craters = try #require(ShippedData.catalog.places.first { $0.name == "Craters of the Moon" })
        let pins = [
            SavedSpot(id: "a", name: "Craters of the Moon", coordinate: Coordinate(lat: craters.lat + 0.003, lon: craters.lon),
                      listName: "Want to go", isApproximate: true),
            SavedSpot(id: "b", name: "Lakeside bakery", coordinate: Coordinate(lat: -38.70, lon: 176.09),
                      listName: "Want to go", isApproximate: true),
            SavedSpot(id: "c", name: "Home", coordinate: Coordinate(lat: -38.69, lon: 176.07), listName: GoogleTakeout.labelledListName),
        ]
        var withCraters = 0
        var withBakery = 0
        for d in 0..<6 {
            let list = ideas(Self.taupo, nz(2026, 12, 16 + d, 9), limit: 6, saved: pins)
            #expect(!list.contains { $0.hero.name == "Home" })
            if let idea = list.first(where: { $0.hero.placeID == craters.id }) {
                withCraters += 1
                #expect(idea.listNote == "On your Want to go list")
                #expect(idea.hero.savedID == "a")
            }
            if let idea = list.first(where: { $0.hero.savedID == "b" }) {
                withBakery += 1
                #expect(idea.hero.isApproximate)
                #expect(idea.driveText.hasPrefix("Roughly"))
                #expect(idea.kindLabel == "Saved place")
            }
        }
        #expect(withCraters >= 5)
        #expect(withBakery >= 1)
    }

    // MARK: Words

    @Test func `words come from the data`() {
        let banned = ["best", "must", "amazing", "stunning", "crowd", "busy", "quiet", "open", "closed", "full flow"]
        for origin in Self.origins {
            for now in Self.moments {
                for idea in ideas(origin, now) {
                    let words = ([idea.posterTitle, idea.tagline, idea.kindLabel, idea.driveText]
                        + idea.steps.map(\.line)).joined(separator: " ").lowercased()
                    for word in banned where !idea.hero.name.lowercased().contains(word) {
                        #expect(!words.contains(" \(word)"), "\(word) in \(words)")
                    }
                    #expect(!words.contains("\u{2014}"))
                    #expect(!idea.posterTitle.isEmpty && idea.posterTitle.count <= 34, "\(idea.posterTitle)")
                    #expect(idea.steps.count >= 1 && idea.steps.count <= 3)
                    if !idea.hero.isApproximate, idea.driveMinutes != nil { #expect(idea.driveText.hasPrefix("About ")) }
                }
            }
        }
    }

    // MARK: Second round: mourning, thin posters, city leads, foot-only places

    @Test func `places of mourning and non-outings are known by their words`() throws {
        let catalog = ShippedData.catalog
        func named(_ name: String) throws -> Place {
            try #require(catalog.places.first { $0.name == name }, "\(name) is in the shipped data")
        }
        for name in [
            "Pike River Mine", "Pike29 Memorial Track", "Brunner Mine", "Cave Creek Memorial Track/Kotihotiho",
            "Kaimai Air Crash Memorial", "New Zealand National Airways Corporation Flight 441", "HMS Orpheus Graves",
            "Gillespies Beach Miners Cemetery", "Featherston prisoner of war camp", "SS Tararua", "MV Rena",
            "Dunedin Cenotaph", "Tomb of Tahupōtiki Wiremu Rātana", "Battle of Ōrākau",
        ] {
            let place = try named(name)
            #expect(place.isPlaceOfMourning, "\(name)")
            #expect(!place.suitsADayOut, "\(name)")
        }
        for name in ["Mid Canterbury Rugby", "Ōtautahi", "Our City O-Tautahi", "Wellington", "West Coast Rugby"] {
            #expect(try named(name).isNotAnOuting, "\(name)")
        }
        // Museums that bear the words, and ordinary places with a lookalike word, are fine.
        for name in [
            "Tāmaki Paenga Hira / Auckland War Memorial Museum", "Rugby Museum", "School of Mines",
            "Paihia School Road Track", "Port Waikato", "Wai-o-Tapu Thermal Wonderland", "Tikitapu Nature Walk",
            "Larnach Castle", "Christchurch Art Gallery Te Puna o Waiwhetū", "Urupukapuka Island Walk",
        ] {
            #expect(try named(name).suitsADayOut, "\(name)")
        }
    }

    @Test func `never a place of mourning or a non-outing, hero or second stop`() {
        for origin in Self.somberOrigins {
            for now in Self.moments + (0..<7).map({ nz(2026, 12, 16 + $0, 9) }) {
                for idea in ideas(origin, now, limit: 6) {
                    for step in idea.steps {
                        guard let id = step.placeID, let place = ShippedData.catalog.place(id: id) else { continue }
                        #expect(place.suitsADayOut, "\(place.name) in \(idea.posterTitle)")
                    }
                }
            }
        }
    }

    @Test func `a poster with little to say needs fame, looks or a photo, and never leads`() throws {
        var heroes = 0
        for origin in Self.origins + Self.somberOrigins {
            for now in Self.moments {
                let list = ideas(origin, now, limit: 6)
                for (i, idea) in list.enumerated() {
                    guard let id = idea.hero.placeID, let place = ShippedData.catalog.place(id: id),
                          DayIdeas.saysLittle(place) else { continue }
                    heroes += 1
                    #expect(place.notability >= 70 || DayIdeas.looksThePart(place), "\(place.name)")
                    let first = list.firstIndex { $0.occasion != .tonight }
                    #expect(i != first, "\(place.name) leads at \(origin)")
                }
            }
        }
        #expect(heroes > 0)
        // A plain-named one appears only with a photo.
        let catalog = ShippedData.catalog
        let plain = try #require(catalog.places.first {
            DayIdeas.saysLittle($0) && $0.notability < 70 && !DayIdeas.looksThePart($0) && $0.notability >= 40
                && $0.suitsADayOut && DayIdeas.isLikelyByRoad($0, catalog: catalog)
        })
        let context = DayIdeas.Context(catalog: catalog, origin: plain.coordinate, now: nz(2026, 12, 16, 9), towns: ShippedData.towns)
        let clock = DayIdeas.Clock(context: context)
        let plan = try #require(clock.plans.first)
        #expect(DayIdeas.evaluate(place: plain, distance: 0, drive: 0, saved: nil, plan: plan, context: context, clock: clock) == nil)
        var withPhoto = context
        withPhoto.photoIDs = [plain.id]
        let candidate = try #require(DayIdeas.evaluate(
            place: plain, distance: 0, drive: 0, saved: nil, plan: plan, context: withPhoto, clock: clock
        ))
        #expect(candidate.isThin)
    }

    @Test func `a bundled photo helps a little`() throws {
        let context = DayIdeas.Context(catalog: ShippedData.catalog, origin: Self.taupo, now: nz(2026, 12, 16, 9), towns: ShippedData.towns)
        let clock = DayIdeas.Clock(context: context)
        let plan = try #require(clock.plans.first)
        let pool = DayIdeas.candidates(plan: plan, context: context, clock: clock, wide: false)
        let some = try #require(pool.first { $0.place != nil })
        var withPhoto = context
        withPhoto.photoIDs = [try #require(some.place?.id)]
        let boosted = try #require(DayIdeas.candidates(plan: plan, context: withPhoto, clock: clock, wide: false)
            .first { $0.hero.id == some.hero.id })
        #expect(boosted.quality == some.quality + 5)
    }

    @Test func `city leads take turns, and the first three change, over a fortnight with no history`() {
        for (name, origin) in [("Wellington", Self.wellington), ("Auckland", Self.auckland),
                               ("Christchurch", Self.christchurch), ("Queenstown", Self.queenstown)] {
            var threes: [Set<String>] = []
            var counts: [String: Int] = [:]
            for d in 0..<14 {
                let top = ideas(origin, nz(2026, 12, 16 + d, 9), limit: 4).prefix(3).map(\.hero.id)
                threes.append(Set(top))
                for id in top { counts[id, default: 0] += 1 }
            }
            for (a, b) in zip(threes, threes.dropFirst()) { #expect(a != b, "\(name): the same three two days running") }
            #expect(Set(threes).count >= 7, "\(name): \(Set(threes).count) different first threes")
            let most = counts.values.max() ?? 0
            #expect(most <= 11, "\(name): one place in the first three on \(most) of 14 days")
        }
    }

    @Test func `a lake or lookout reached only on foot is offered as its track`() throws {
        let catalog = ShippedData.catalog
        let emerald = try #require(catalog.places.first { $0.name == "Emerald Lakes" })
        #expect(DayIdeas.isFootOnly(emerald, catalog: catalog, towns: ShippedData.towns))
        // A short walk from the car is not foot-only.
        for name in ["Hokitika Gorge", "Humboldt Falls", "Clay Cliffs", "Mount Victoria Lookout"] {
            let place = try #require(catalog.places.first { $0.name == name })
            #expect(!DayIdeas.isFootOnly(place, catalog: catalog, towns: ShippedData.towns), "\(name)")
        }
        for origin in [Self.turangi, Coordinate(lat: -39.2870, lon: 175.7480), Coordinate(lat: -39.2006, lon: 175.5408)] {
            for now in Self.moments {
                for idea in ideas(origin, now, limit: 6) {
                    #expect(!idea.steps.contains { $0.placeID == emerald.id }, "\(idea.posterTitle)")
                }
            }
        }
    }

    @Test func `the line under the subtitle never repeats the kind`() {
        var leads = 0
        for origin in Self.origins + [Self.christchurch] {
            for now in Self.moments {
                for idea in ideas(origin, now, limit: 6) {
                    let kind = idea.kindLabel.lowercased()
                    if let todo = idea.whatToDo {
                        #expect(!todo.lowercased().contains(kind), "\(todo) under \(idea.kindLabel)")
                        #expect(!todo.contains(" near "), "\(todo)")
                    }
                    if idea.leadLine != idea.tagline {
                        leads += 1
                        #expect(!idea.leadLine.lowercased().hasPrefix(kind), "\(idea.leadLine) under \(idea.kindLabel)")
                    }
                    #expect(idea.leadDetail != idea.leadLine)
                }
            }
        }
        #expect(leads > 100)
        // Wellington, the review's case: Zealandia no longer reads "Wildlife near Kelburn".
        let zealandia = (0..<7).flatMap { ideas(Self.wellington, nz(2026, 12, 16 + $0, 9), limit: 6) }.first { $0.posterTitle == "Zealandia" }
        if let zealandia { #expect(zealandia.leadLine != "Wildlife near Kelburn") }
    }

    @Test func `an idea is for the day: a place that opens later still counts`() throws {
        func museum(_ hours: String) -> Place {
            Place(id: "m", kind: .sight, name: "Town Museum", lat: -41.2865, lon: 174.7762, hours: hours,
                  sight: SightInfo(notability: 80, category: "Museum", fee: .free), source: .osm)
        }
        // 16 December 2026 is a Wednesday; he would arrive at 9 am.
        let cases: [(String, Bool, String?)] = [
            ("Mo-Su 08:00-17:00", true, "Open until 5 pm, free entry"),
            ("Mo-Su 10:00-18:00", true, "Opens 10 am, free entry"),
            ("Mo-Su 14:00-17:00", true, "Opens 2 pm, free entry"),
            ("Mo-Su 08:00-09:30", false, nil),  // shuts within the hour
            ("Mo-Su 14:00-15:00", false, nil),  // too short a window
            ("Sa,Su 10:00-16:00", false, nil),  // shut for the rest of the day
        ]
        var scores: [String: Double] = [:]
        for (hours, offered, line) in cases {
            let place = museum(hours)
            let context = DayIdeas.Context(catalog: PlaceCatalog(places: [place]), origin: place.coordinate, now: nz(2026, 12, 16, 9))
            let clock = DayIdeas.Clock(context: context)
            let plan = try #require(clock.plans.first)
            let result = DayIdeas.evaluate(place: place, distance: 0, drive: 0, saved: nil, plan: plan, context: context, clock: clock)
            #expect((result != nil) == offered, "\(hours)")
            if let result { scores[hours] = result.quality }
            if offered { #expect(place.dayAction(arriving: nz(2026, 12, 16, 9)) == line, "\(hours)") }
        }
        // Going early costs nothing; opening only in the afternoon steps back a little.
        #expect(scores["Mo-Su 10:00-18:00"] == scores["Mo-Su 08:00-17:00"])
        #expect(try #require(scores["Mo-Su 14:00-17:00"]) < scores["Mo-Su 10:00-18:00"] ?? 0)
    }

    @Test func `Te Papa stays possible at breakfast and goes at half past five`() throws {
        let catalog = ShippedData.catalog
        let tePapa = try #require(catalog.place(id: "osm:w190557095"))
        func candidate(_ now: Date) throws -> DayIdeas.Candidate? {
            let context = DayIdeas.Context(catalog: catalog, origin: Self.wellington, now: now, towns: ShippedData.towns)
            let clock = DayIdeas.Clock(context: context)
            let plan = try #require(clock.plans.first)
            let drive = try #require(Landmass.drivingMinutes(from: Self.wellington, to: tePapa.coordinate))
            return DayIdeas.evaluate(
                place: tePapa, distance: Geo.distance(Self.wellington, tePapa.coordinate), drive: drive, saved: nil,
                plan: plan, context: context, clock: clock
            )
        }
        for hour in [7, 8, 9] {
            #expect(try candidate(nz(2026, 12, 16, hour)) != nil, "\(hour) am")
        }
        #expect(try candidate(nz(2026, 12, 16, 17, 30)) == nil)
        #expect(tePapa.dayAction(arriving: nz(2026, 12, 16, 7, 10)) == "Opens 10 am, free entry")
    }

    @Test func `through the day in the cities the lead has something to say and nothing is shut for the day`() {
        let cities = [Self.wellington, Self.auckland, Self.christchurch, Self.queenstown]
        for origin in cities {
            for day in [15, 16] {
                for hour in [7, 9, 11, 14, 16] {
                    let now = nz(2026, 12, day, hour)
                    let list = ideas(origin, now, limit: 5)
                    #expect(!list.isEmpty)
                    if let lead = list.first(where: { $0.occasion != .tonight }) {
                        #expect(lead.whatToDo != nil || lead.listNote != nil || lead.nearbyLine != nil,
                                "\(lead.posterTitle) leads at \(hour):00 with \(lead.leadLine)")
                    }
                    for idea in list where idea.occasion == .today || idea.occasion == .thisEvening {
                        guard let id = idea.hero.placeID, let place = ShippedData.catalog.place(id: id) else { continue }
                        let arrival = now.addingTimeInterval(Double(idea.driveMinutes ?? 0) * 60)
                        #expect(place.dayWindow(arriving: arrival) != nil, "\(place.name) is shut for the day at \(hour):00")
                    }
                }
            }
        }
    }

    @Test func `camps that must be booked say so`() throws {
        let catchpool = try #require(ShippedData.catalog.places.first { $0.name == "Catchpool Camp Ground" })
        #expect(catchpool.camp?.bookingRequired == true)
        // Parked beside it at night, Catchpool is tonight's camp, flagged.
        let night = try #require(ideas(catchpool.coordinate, nz(2026, 12, 16, 22)).first)
        #expect(night.hero.placeID == catchpool.id)
        #expect(night.steps.first?.bookingRequired == true)
        // Every sleep step matches the data.
        for origin in Self.origins {
            for idea in ideas(origin, nz(2026, 12, 16, 13)) {
                for step in idea.steps where step.role == .sleep {
                    let place = try #require(step.placeID.flatMap(ShippedData.catalog.place(id:)))
                    #expect(step.bookingRequired == (place.camp?.bookingRequired == true))
                }
            }
        }
    }

    @Test func `fast enough for every location update`() {
        let clock = ContinuousClock()
        _ = ideas(Self.taupo, nz(2026, 12, 16, 9))
        let elapsed = clock.measure {
            for origin in Self.origins { _ = ideas(origin, nz(2026, 12, 16, 9)) }
        }
        // Debug build, twelve places: well under a second (about 10 ms each in release).
        #expect(elapsed < .seconds(3))
    }
}

@Suite("Day idea words")
struct DayIdeaWordsTests {
    @Test(arguments: [
        ("Hooker Valley Track", "Hooker Valley"),
        ("Roys Peak Track", "Roys Peak"),
        ("Kepler Track", "Kepler Track"),
        ("Heaphy Track", "Heaphy Track"),
        ("Tongariro Alpine Crossing", "Tongariro Alpine Crossing"),
        ("Cape Reinga/Te Rerenga Wairua Lighthouse Walk", "Cape Reinga"),
        ("Wairēinga / Bridal Veil Falls", "Bridal Veil Falls"),
        ("Moeraki Boulders / Kaihinaki", "Moeraki Boulders"),
        ("Nugget Point/Tokata walks", "Nugget Point"),
        ("Mt Ngongotahā Jubilee Track", "Mt Ngongotahā Jubilee Track"),
        ("Cape Foulwind Walkway", "Cape Foulwind"),
        ("Ben Lomond Track", "Ben Lomond"),
        ("Huka Falls to Aratiatia Rapids Track", "Huka Falls to Aratiatia Rapids"),
        ("Pancake Rocks and Blowholes", "Pancake Rocks"),
        ("Ashburton Art Gallery & Heritage Centre", "Ashburton Art Gallery"),
        ("Museum of New Zealand Te Papa Tongarewa", "Te Papa"),
        ("Tui Mine Track (from Te Aroha Summit to town)", "Tui Mine"),
        ("Clifden Caves - Lower Entrance", "Clifden Caves"),
        ("Ōkere Falls Track", "Ōkere Falls"),
        ("Rings Beach Loop Track", "Rings Beach"),
    ])
    func `poster titles`(name: String, title: String) {
        #expect(PosterNames.shorten(name) == title)
    }

    @Test func `camp poster titles`() {
        #expect(PosterNames.campTitle("Hipapatua/Reid's Farm Campsite", locality: "Taupō") == "Hipapatua / Reid's Farm")
        #expect(PosterNames.campTitle("Hampshire Holiday Parks - Queenstown Lakeview", locality: nil) == "Queenstown Lakeview")
        #expect(PosterNames.campTitle("Freedom camping, New Windsor", locality: nil) == "New Windsor")
        #expect(PosterNames.campTitle("Freedom camping", locality: "Ōkārito") == "Ōkārito")
        #expect(PosterNames.campTitle("Tapotupotu Campground", locality: nil) == "Tapotupotu Campground")
    }

    @Test func `great walks keep their track word`() {
        let routeburn = Place(
            id: "doc:routeburn", kind: .walk, name: "Routeburn Track", lat: -44.8, lon: 168.1,
            sight: SightInfo(notability: 100, walk: WalkInfo(type: .greatWalk, minDays: 2, maxDays: 4, route: .oneWay)),
            source: .doc
        )
        #expect(routeburn.posterTitle == "Routeburn Track")
        #expect(routeburn.overnightTagline == "A 2-4 day Great Walk. Walk in a little way and back")
    }

    @Test func `walk words`() {
        func walk(_ minutes: Int, _ route: WalkRoute?, grade: WalkDifficulty? = .easy) -> Place {
            Place(id: "w", kind: .walk, name: "Test Track", lat: -41, lon: 174,
                  sight: SightInfo(notability: 50, walk: WalkInfo(type: .shortWalk, minMinutes: minutes, maxMinutes: minutes,
                                                                  route: route, difficulty: grade)),
                  source: .doc)
        }
        #expect(walk(45, .returnTrip).dayTagline() == "A 45 min return walk, easy")
        #expect(walk(120, .loop).dayDetail == "2 h loop")
        #expect(walk(90, .oneWay).dayDetail == "1 h 30 min one way, 3 h there and back")
        #expect(walk(8, nil, grade: nil).dayTagline() == "An 8 min walk")
        #expect(walk(330, .returnTrip, grade: .intermediate).dayTagline() == "A big day out: 5 h 30 min return, intermediate")
    }

    @Test func `what to do there leads with a fact and never names the kind`() {
        func walk(_ minutes: Int, _ route: WalkRoute?, grade: WalkDifficulty? = .easy) -> Place {
            Place(id: "w", kind: .walk, name: "Test Track", lat: -41, lon: 174,
                  sight: SightInfo(notability: 50, walk: WalkInfo(type: .shortWalk, minMinutes: minutes, maxMinutes: minutes,
                                                                  route: route, difficulty: grade)),
                  source: .doc)
        }
        #expect(walk(45, .returnTrip).dayAction() == "Walk there and back in 45 min, easy")
        #expect(walk(120, .loop).dayAction() == "Walk the loop in 2 h, easy")
        #expect(walk(90, .oneWay, grade: nil).dayAction() == "Walk 1 h 30 min one way, 3 h there and back")
        #expect(walk(330, .returnTrip, grade: .intermediate).dayAction() == "Start early: 5 h 30 min return, intermediate")
        let routeburn = Place(
            id: "r", kind: .walk, name: "Routeburn Track", lat: -44.8, lon: 168.1,
            sight: SightInfo(notability: 100, walk: WalkInfo(type: .greatWalk, minDays: 2, maxDays: 4, route: .oneWay)), source: .doc
        )
        #expect(routeburn.overnightAction == "Walk in a little way and back. The whole track takes 2-4 days")

        let falls = Place(id: "f", kind: .waterfall, name: "Huka Falls", lat: -38.6, lon: 176.1, locality: "Taupō",
                          sight: SightInfo(notability: 90, heightMeters: 11), source: .osm)
        #expect(falls.dayAction() == "An 11 m drop")
        let museum = Place(id: "m", kind: .sight, name: "Town Museum", lat: -41, lon: 174, hours: "Mo-Su 09:00-17:00",
                           sight: SightInfo(notability: 60, category: "Museum", fee: .free), source: .osm)
        #expect(museum.dayAction(arriving: nz(2026, 12, 16, 10)) == "Open until 5 pm, free entry")
        #expect(museum.dayAction() == "Free entry")
        let lookout = Place(id: "l", kind: .viewpoint, name: "Mac's Lookout", lat: -41, lon: 174,
                            sight: SightInfo(notability: 50), source: .osm)
        #expect(lookout.dayAction(evening: nz(2026, 12, 16, 20, 36)) == "Sunset 8:36 pm")
        // Nothing beyond the kind: nil, and Today leads with the next stop instead.
        #expect(lookout.dayAction() == nil)
        let zoo = Place(id: "z", kind: .sight, name: "Zealandia", lat: -41.29, lon: 174.75, locality: "Kelburn",
                        facilities: [.wheelchair], sight: SightInfo(notability: 90, category: "Wildlife"), source: .osm)
        #expect(zoo.dayAction() == nil)
    }

    @Test func `the lead line falls back in a fixed order`() {
        let hero = DayIdea.Hero(id: "place:x", name: "Museum of New Zealand Te Papa Tongarewa", coordinate: Coordinate(lat: -41, lon: 174))
        let main = DayIdea.Step(role: .main, name: hero.name, detail: nil, coordinate: hero.coordinate, kind: .sight, distanceFromHeroMeters: 0)
        let near = DayIdea.Step(role: .nearby, name: "Wellington Botanic Garden", detail: nil, coordinate: hero.coordinate,
                                kind: .sight, distanceFromHeroMeters: 1_000)
        func idea(_ steps: [DayIdea.Step], whatToDo: String? = nil, list: String? = nil, near locality: String? = nil) -> DayIdea {
            DayIdea(id: "i", occasion: .today, hero: hero, posterTitle: "Te Papa", kindLabel: "Museum", tagline: "A museum",
                    driveMinutes: 10, distanceMeters: 5_000, steps: steps, listNote: list, blurb: "A line.",
                    whatToDo: whatToDo, nearLocality: locality)
        }
        #expect(idea([main, near], whatToDo: "Free entry").leadLine == "Free entry")
        #expect(idea([main, near], whatToDo: "Free entry", list: "On your Want to go list").leadDetail == "On your Want to go list")
        #expect(idea([main, near], list: "On your Want to go list").leadLine == "On your Want to go list")
        #expect(idea([main, near]).leadLine == "Then Wellington Botanic Garden, 1.0 km on")
        #expect(idea([main, near]).leadDetail == "A line.")
        #expect(idea([main], near: "Near Wellington").leadLine == "Near Wellington")
        #expect(idea([main]).leadLine == "Museum of New Zealand Te Papa Tongarewa")
    }

    @Test func `sight and camp words`() {
        let falls = Place(id: "f", kind: .waterfall, name: "Huka Falls", lat: -38.6, lon: 176.1, locality: "Taupō",
                          sight: SightInfo(notability: 90, heightMeters: 11), source: .osm)
        #expect(falls.dayTagline() == "An 11 m waterfall near Taupō")
        #expect(falls.dayTagline(nameLocality: false) == "An 11 m waterfall")
        let beach = Place(id: "b", kind: .beach, name: "Ocean Beach", lat: -41, lon: 174, locality: "Oban",
                          sight: SightInfo(notability: 50), source: .osm)
        #expect(beach.dayTagline(evening: nz(2026, 12, 16, 21, 38)) == "A beach near Oban, sunset 9:38 pm")
        let camp = Place(id: "c", kind: .camp, name: "Tukino carpark", lat: -39.2, lon: 175.7, facilities: [.toilets],
                         camp: CampInfo(type: .freedom, fee: .free, selfContainedOnly: true), source: .council)
        #expect(camp.campPhrase == "Free, self-contained only")
        #expect(camp.tonightTagline == "Free, self-contained only, toilets")
        let doc = Place(id: "d", kind: .camp, name: "DOC", lat: -41, lon: 174,
                        camp: CampInfo(type: .doc, fee: .paid, costText: "$15 per night"), source: .doc)
        #expect(doc.campPhrase == "DOC campsite, $15 a night")
    }

    @Test func `drive time reads as an estimate`() {
        #expect(Format.roundedDriveMinutes(3) == 3)
        #expect(Format.roundedDriveMinutes(42) == 40)
        #expect(Format.roundedDriveMinutes(43) == 45)
        #expect(Format.roundedDriveMinutes(127) == 130)
        let hero = DayIdea.Hero(id: "x", name: "X", coordinate: Coordinate(lat: 0, lon: 0))
        var idea = DayIdea(id: "x", occasion: .today, hero: hero, posterTitle: "X", kindLabel: "Beach", tagline: "",
                           driveMinutes: 127, distanceMeters: 100_000, steps: [], listNote: nil)
        #expect(idea.driveText == "About 2 h 10 min away")
        idea.driveMinutes = nil
        #expect(idea.driveText == "Here")
    }
}

@Suite("Landmass")
struct LandmassTests {
    @Test func `islands and drive areas`() {
        #expect(Landmass.of(Coordinate(lat: -41.2865, lon: 174.7762)) == .northIsland)  // Wellington
        #expect(Landmass.of(Coordinate(lat: -41.29, lon: 174.00)) == .southIsland)  // Picton
        #expect(Landmass.of(Coordinate(lat: -41.61, lon: 175.29)) == .northIsland)  // Cape Palliser
        #expect(Landmass.of(Coordinate(lat: -41.73, lon: 174.27)) == .southIsland)  // Cape Campbell
        #expect(Landmass.of(Coordinate(lat: -40.50, lon: 172.80)) == .southIsland)  // Farewell Spit
        #expect(Landmass.of(Coordinate(lat: -39.28, lon: 173.75)) == .northIsland)  // Cape Egmont
        #expect(Landmass.of(Coordinate(lat: -46.60, lon: 168.34)) == .southIsland)  // Bluff
        #expect(Landmass.of(Coordinate(lat: -46.90, lon: 168.13)) == .stewartIsland)  // Oban
        #expect(Landmass.of(Coordinate(lat: -36.80, lon: 175.05)) == .waiheke)
        #expect(Landmass.of(Coordinate(lat: -43.95, lon: -176.56)) == .chathams)
        #expect(DriveArea.of(Coordinate(lat: -43.389, lon: 170.183)) == .westCoast)  // Franz Josef
        #expect(DriveArea.of(Coordinate(lat: -43.735, lon: 170.096)) == .aoraki)  // Aoraki Mount Cook Village
        #expect(DriveArea.of(Coordinate(lat: -44.23, lon: 169.23)) == .open(.southIsland))  // Makarora
        #expect(DriveArea.of(Coordinate(lat: -42.52, lon: 172.83)) == .open(.southIsland))  // Hanmer Springs
        #expect(DriveArea.of(Coordinate(lat: -42.12, lon: 171.86)) == .westCoast)  // Reefton
        #expect(DriveArea.of(Coordinate(lat: -44.6717, lon: 167.9256)) == .milford)
        #expect(DriveArea.of(Coordinate(lat: -45.414, lon: 167.718)) == .open(.southIsland))  // Te Anau
        #expect(DriveArea.of(Coordinate(lat: -36.83, lon: 175.70)) == .coromandel)  // Whitianga
    }

    @Test func `drive estimates are within 20 percent of known drives`() throws {
        let drives: [(String, Coordinate, Coordinate, Int)] = [
            ("Queenstown to Milford Sound", Coordinate(lat: -45.0312, lon: 168.6626), Coordinate(lat: -44.6414, lon: 167.8974), 240),
            ("Te Anau to Milford Sound", Coordinate(lat: -45.4145, lon: 167.7180), Coordinate(lat: -44.6414, lon: 167.8974), 120),
            ("Taupō to Whakapapa", Coordinate(lat: -38.6857, lon: 176.0702), Coordinate(lat: -39.2006, lon: 175.5408), 80),
            ("Haast to Wānaka", Coordinate(lat: -43.8800, lon: 169.0420), Coordinate(lat: -44.7000, lon: 169.1320), 110),
            ("Picton to Kaikōura", Coordinate(lat: -41.2906, lon: 174.0010), Coordinate(lat: -42.4008, lon: 173.6814), 120),
            ("Wellington to Masterton", Coordinate(lat: -41.2865, lon: 174.7762), Coordinate(lat: -40.9511, lon: 175.6575), 100),
            ("Auckland to Whitianga", Coordinate(lat: -36.8485, lon: 174.7633), Coordinate(lat: -36.8333, lon: 175.7000), 160),
        ]
        for (name, from, to, real) in drives {
            let estimate = try #require(Landmass.drivingMinutes(from: from, to: to), "\(name)")
            let error = abs(Double(estimate) / Double(real) - 1)
            #expect(error <= 0.2, "\(name): \(estimate) min against \(real)")
            #expect(Landmass.drivingMinutes(from: to, to: from) == estimate, "\(name) both ways")
        }
        #expect(Landmass.drivingMinutes(from: Coordinate(lat: -41.2865, lon: 174.7762), to: Coordinate(lat: -41.29, lon: 174.00)) == nil)
    }

    @Test func `driving legs go through the passes`() throws {
        let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
        let picton = Coordinate(lat: -41.29, lon: 174.00)
        #expect(Landmass.drivingLegsMeters(from: wellington, to: picton) == nil)
        let taupo = Coordinate(lat: -38.6857, lon: 176.0702)
        let napier = Coordinate(lat: -39.49, lon: 176.91)
        #expect(Landmass.drivingLegsMeters(from: taupo, to: napier) == Geo.distance(taupo, napier))
        let franz = Coordinate(lat: -43.389, lon: 170.183)
        let village = Coordinate(lat: -43.735, lon: 170.096)
        let legs = try #require(Landmass.drivingLegsMeters(from: franz, to: village))
        #expect(legs > 250_000)
        #expect(Landmass.drivingLegsMeters(from: Coordinate(lat: -45.414, lon: 167.718), to: Coordinate(lat: -45.40, lon: 167.09)) == nil)
    }
}

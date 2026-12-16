import Foundation
import SallyCore

// The CarPlay screens as plain values. Everything in this file is pure: a `CarPlayInput`
// snapshot goes in, descriptions of sections and items come out. `CarPlayListRenderer`
// turns them into templates; the unit tests read them directly.
//
// Words come from SallyCore (`Format`, `Display`) and the app's shared helpers
// (`TonightWords`, `PlaceCategory.title`, `DieselFormat`), so the car says exactly what
// the phone says.

/// What a list item does when chosen.
nonisolated enum CarPlayAction: Hashable, Sendable {
    /// Not selectable.
    case none
    /// Start driving directions, then show the place's details behind Maps.
    case go(CarPlayDestination)
    /// Open a category's ranked list.
    case category(PlaceCategory)
    /// Open the best things of one kind to see near here: walks, waterfalls.
    case sights(PlaceKind)
    /// Open the van's power: the sun, both batteries, where to top up.
    case power
}

/// The image at the leading edge of a row. All round and flat, like the phone's tiles.
nonisolated enum CarPlayArtwork: Hashable, Sendable {
    /// An ink spot with a paper pictogram, like `ServiceTile`.
    case spot(symbol: String)
    /// A sunlight spot with an ink pictogram, like `ServiceTile`'s lamp tone: tonight's camp.
    case lamp(symbol: String)
    /// The place's bundled photo, like `PlaceTile`; its spot stands in until it has decoded.
    case photo(placeID: String, symbol: String)
    /// A flame spot with a paper pictogram: the chosen pin on the map.
    case selected(symbol: String)
}

nonisolated struct CarPlayItem: Hashable, Sendable {
    var text: String
    var detail: String?
    var artwork: CarPlayArtwork?
    var action: CarPlayAction = .none
    /// A chevron, for rows that open another list.
    var showsDisclosure = false
    /// A bar under the row, 0 to 1: how full a battery is, how hard the sun is shining. The
    /// bar takes the start of the second line, so a row with one keeps its detail to
    /// `barredDetailLength` characters.
    var progress: Double?
    /// A row that only tells something, such as a battery's level: it does nothing when
    /// chosen, but reads at full strength, unlike an answer that is missing ("Nothing nearby").
    var informs = false

    var isEnabled: Bool { action != .none || informs }

    /// What a second line keeps beside a bar on the standard screen.
    static let barredDetailLength = 30
}

nonisolated struct CarPlaySection: Hashable, Sendable {
    var header: String?
    var items: [CarPlayItem]
}

/// One list template's content, or the empty view it shows instead.
nonisolated struct CarPlayList: Hashable, Sendable {
    var sections: [CarPlaySection] = []
    var emptyTitle: String?
    var emptySubtitle: String?
    var showsSpinnerWhileEmpty = false

    var itemCount: Int { sections.reduce(0) { $0 + $1.items.count } }

    /// Same number of sections, same headers and the same number of items in each: the
    /// template can keep its rows and update their text and images in place, which keeps
    /// the scroll position and never flickers.
    func hasSameShape(as other: CarPlayList) -> Bool {
        sections.count == other.sections.count
            && zip(sections, other.sections).allSatisfy { $0.header == $1.header && $0.items.count == $1.items.count }
    }

    /// Trimmed to what the car shows. Sections past `maxSections` go, then items past
    /// `maxItems` across all sections; sections left empty go too.
    func limited(to limits: CarPlayLimits) -> CarPlayList {
        var copy = self
        var remaining = limits.maxItems
        copy.sections = Array(sections.prefix(limits.maxSections)).compactMap { section in
            guard remaining > 0 else { return nil }
            var section = section
            section.items = Array(section.items.prefix(remaining))
            remaining -= section.items.count
            return section.items.isEmpty ? nil : section
        }
        return copy
    }
}

/// How much a list may hold: the car's limits (`CPListTemplate.maximumItemCount` and
/// `maximumSectionCount`, read at runtime) and Sally's own cap for long lists.
nonisolated struct CarPlayLimits: Hashable, Sendable {
    var maxItems: Int
    var maxSections: Int

    /// Some cars cut lists to 12 rows while driving (CarPlay Developer Guide, list
    /// template), and more than a dozen places is not a glance anyway.
    static let drivingCap = 12

    /// The car's limits, with long lists capped at `drivingCap`.
    func capped() -> CarPlayLimits {
        CarPlayLimits(maxItems: min(maxItems, Self.drivingCap), maxSections: maxSections)
    }
}

/// Everything the CarPlay screens are built from, copied out of the model at one moment.
nonisolated struct CarPlayInput: Sendable {
    enum Status: Hashable, Sendable {
        case ready
        /// The bundled dataset is loading, or answers are being worked out.
        case readingData
        /// The bundled files are missing or unreadable.
        case dataMissing
        /// Location permission is not answered yet; the prompt is waiting on the phone.
        case needsPermission
        /// Waiting for a first location fix.
        case findingLocation
        /// No fix after waiting a while (`LocationProvider.patience`). Recovers on its own.
        case noFix
        /// Location is denied or restricted for Sally.
        case locationOff
    }

    /// Where answers are measured from, for the Today header.
    enum Area: Hashable, Sendable {
        /// Following the van: "Near Taupō".
        case near(String)
        /// The phone is planning around a town: "Planning around Taupō".
        case planning(String)
        /// Measured from the last known position until a fresh fix: "Last known, near Taupō".
        case lastKnown(String)
    }

    /// Saved things near enough to matter on a drive.
    struct Saved: Sendable {
        /// Within `radius`, nearest first.
        var hits: [SavedItemHit] = []
        /// How far the nearest saved thing beyond `radius` is, if there is one.
        var nearestBeyond: Double?
        var radius: Double = SavedScope.nearbyRadius
    }

    /// Today's ideas, from the same `DayPlanner` as the phone's posters, with what the car
    /// needs to send Malin to them.
    struct Ideas: Sendable {
        /// Best first, as the phone's pager shows them.
        var ideas: [DayIdea] = []
        /// Dataset places the ideas name (heroes and steps), by `Place.id`.
        var places: [String: Place] = [:]
        /// His saved things the ideas name, by `SavedItem.id`.
        var saved: [String: SavedItem] = [:]
        /// Drive times Maps has worked out, by `Place.id`. Everything else is an estimate.
        var driveMinutes: [String: Int] = [:]
    }

    /// The best things of one kind to see near here, as the phone's Search browses them.
    struct Sights: Sendable {
        var kind: PlaceKind
        /// How far it looked: within an hour, wider where nothing of the kind is that close.
        var reach: DiscoverReach
        /// Best first by `DiscoverRanking`.
        var hits: [PlaceHit]
    }

    /// The Map tab: Today on a map, around the van or around where he moved the map.
    struct Map: Sendable {
        /// Where he has moved the map to, away from the van, and the town nearest it.
        struct Anchor: Hashable, Sendable {
            var coordinate: Coordinate
            var town: String?
        }

        /// What stands around the anchor, ranked from there.
        struct Around: Sendable {
            /// Best first per need.
            var needs: [Essential: [PlaceHit]]
            /// The best things to see near it, best first.
            var sights: [PlaceHit]
        }

        /// Nil while the pins follow the van: then the van's answers and ideas stand on it.
        var anchor: Anchor?
        /// Around the anchor. Nil until worked out.
        var around: Around?
    }

    var status: Status
    var now: Date
    var origin: Coordinate?
    var area: Area?
    /// Ranked answers per essential, best first.
    var answers: [Essential: [PlaceHit]] = [:]
    /// Nearest first per top-up.
    var topUps: [TopUp: [PlaceHit]] = [:]
    var saved = Saved()
    var ideas = Ideas()
    /// Kinds with something to see, in `DiscoverSnapshot.kindOrder`. Nil until worked out.
    var sights: [Sights]?
    var map = Map()
    /// Place ids with a bundled photo (`PhotoCatalog`).
    var photoIDs: Set<String> = []
    var profile = TravelProfile()
    var sun: SunTimes?
    /// The van's power. Nil until Malin sets it up on the phone.
    var power: Power?

    func hits(for category: PlaceCategory) -> [PlaceHit] {
        if let essential = category.essential { return answers[essential] ?? [] }
        return topUps[category.topUp!] ?? []
    }

    /// The town the phone is planning around, if it is.
    var planningTown: String? {
        if case .planning(let town) = area { return town }
        return nil
    }
}

nonisolated enum CarPlayContent {
    /// Separates the parts of a row's second line, as the phone does: "Shower, 1.9 km,
    /// open 24 hours".
    static let separator = ", "

    // MARK: Today

    /// The van's power, then the four answers, then the day's ideas, then Tonight.
    ///
    /// Each answer row: the place name, then "Shower, 2.4 km, open 24 hours". With no
    /// answer anywhere the row reads "Shower" and "Nothing nearby" and cannot be chosen.
    /// Ideas read as the phone's posters do: "Huka Falls" over "Waterfall, about 15 min
    /// away". Tonight is where to sleep, on a sunlight spot, then the light that is left
    /// ("Dark in 1 h 38 min" over "Sunset 8:47 pm"), which opens Sleep.
    ///
    /// Power, once it is set up, is the first row, with no header, so it is on screen without
    /// scrolling ("power needs to be 1 tap away", 2026-12-16): whether to top up, over the sun
    /// and the batteries as last heard, which opens the Power list. Being first, it is never
    /// the row a short list cuts.
    ///
    /// At most 4 + 5 + 2 + 1 rows, so a car that cuts lists to 12 while driving keeps them all.
    static func today(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        let answers = Essential.allCases.map { essential -> CarPlayItem in
            let artwork = CarPlayArtwork.spot(symbol: essential.symbolName)
            guard let hit = input.answers[essential]?.first else {
                return CarPlayItem(text: essential.title, detail: Essential.nothingNearby, artwork: artwork)
            }
            let detail = joined([
                essential.title,
                Format.distance(hit.distanceMeters),
                qualifier(for: hit.place, now: input.now).map(lowercasedLead),
            ])
            return CarPlayItem(
                text: hit.place.name, detail: detail, artwork: artwork,
                action: .go(.place(hit.place, distanceMeters: hit.distanceMeters))
            )
        }
        var sections = [CarPlaySection(header: areaHeader(input.area), items: answers)]
        if let power = input.power {
            sections.insert(CarPlaySection(items: [powerItem(power)]), at: 0)
        }

        let camp = tonightCamp(input.ideas.ideas)
        var groups: [(occasion: DayIdea.Occasion, items: [CarPlayItem])] = []
        for idea in input.ideas.ideas.prefix(maximumIdeas) where idea.id != camp?.ideaID {
            let item = ideaItem(idea, input)
            if groups.last?.occasion == idea.occasion {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append((idea.occasion, [item]))
            }
        }
        sections += groups.map { CarPlaySection(header: ideasHeader($0.occasion), items: $0.items) }

        var tonight: [CarPlayItem] = []
        if let camp { tonight.append(campItem(camp, input)) }
        if let sun = input.sun {
            let words = TonightWords(sun, now: input.now)
            tonight.append(CarPlayItem(
                text: words.headline, detail: words.subline, artwork: .spot(symbol: words.symbol),
                action: .category(.sleep), showsDisclosure: true
            ))
        }
        if !tonight.isEmpty { sections.append(CarPlaySection(header: "Tonight", items: tonight)) }
        return CarPlayList(sections: sections).limited(to: limits)
    }

    /// As many ideas as the phone's pager holds (`DayPlanner` asks for five).
    static let maximumIdeas = 5

    /// "Near Taupō", or "Planning around Taupō" when the phone is planning ahead.
    static func areaHeader(_ area: CarPlayInput.Area?) -> String? {
        switch area {
        case .near(let town): "Near \(town)"
        case .planning(let town): "Planning around \(town)"
        case .lastKnown(let town): "Last known, near \(town)"
        case nil: nil
        }
    }

    /// "What today could be", then "This evening", "Tomorrow" as the day turns.
    static func ideasHeader(_ occasion: DayIdea.Occasion) -> String {
        occasion == .today ? "What today could be" : occasion.title
    }

    /// "Waterfall, about 15 min away, Want to go". A car row cuts a line at about 45
    /// characters, so the list is its bare name, as in Saved, and a pin that is only a saved
    /// place does not say so twice.
    static func ideaDetail(_ idea: DayIdea, drive: String) -> String {
        guard let list = idea.listName, !list.isEmpty else {
            let isPin = idea.kindLabel == DayIdea.savedPlaceLabel
            return joined([idea.kindLabel, drive, isPin ? nil : idea.listNote.map(lowercasedLead)])
        }
        return joined([idea.kindLabel == DayIdea.savedPlaceLabel ? nil : idea.kindLabel, drive, list])
    }

    /// One idea: its poster title over what it is and how far, "Short walk, about 40 min
    /// away", then the list it is on.
    static func ideaItem(_ idea: DayIdea, _ input: CarPlayInput) -> CarPlayItem {
        let ideas = input.ideas
        let place = idea.hero.placeID.flatMap { ideas.places[$0] }
        let saved = idea.hero.savedID.flatMap { ideas.saved[$0] }
        let destination = destination(place: place, saved: saved, origin: input.origin)
        let meters = input.origin.map { Geo.distance($0, idea.hero.coordinate) } ?? idea.distanceMeters
        let drive = driveWords(
            meters: meters, isApproximate: idea.hero.isApproximate,
            exactMinutes: idea.hero.placeID.flatMap { ideas.driveMinutes[$0] },
            roadMinutes: input.origin.flatMap { Landmass.drivingMinutes(from: $0, to: idea.hero.coordinate) },
            planningTown: input.planningTown
        )
        let artwork: CarPlayArtwork = place.map { tile(for: $0, photoIDs: input.photoIDs) }
            ?? .spot(symbol: saved?.symbol ?? idea.hero.kind?.symbolName ?? "mappin")
        return CarPlayItem(
            text: idea.posterTitle,
            detail: ideaDetail(idea, drive: drive),
            artwork: artwork,
            action: destination.map(CarPlayAction.go) ?? .none
        )
    }

    /// Where to sleep tonight, from the ideas: the idea that is tonight's camp when it is
    /// late enough for one, otherwise where the lead idea says to sleep after.
    static func tonightCamp(_ ideas: [DayIdea]) -> (ideaID: String?, step: DayIdea.Step, isApproximate: Bool)? {
        if let idea = ideas.prefix(maximumIdeas).first(where: { $0.occasion == .tonight }),
           let main = idea.steps.first(where: { $0.role == .main }) {
            return (idea.id, main, idea.hero.isApproximate)
        }
        guard let sleep = ideas.first?.sleepStep else { return nil }
        return (nil, sleep, false)
    }

    /// Tonight's camp in the Sleep list's words, "4.2 km, free, check the signs on site":
    /// short enough that the legal line is never the part a car row cuts off. The rest of its
    /// rules are in its details.
    private static func campItem(_ camp: (ideaID: String?, step: DayIdea.Step, isApproximate: Bool), _ input: CarPlayInput) -> CarPlayItem {
        let step = camp.step
        let place = step.placeID.flatMap { input.ideas.places[$0] }
        let saved = step.savedID.flatMap { input.ideas.saved[$0] }
        let meters = input.origin.map { Geo.distance($0, step.coordinate) }
        return CarPlayItem(
            text: step.name,
            detail: joined([
                meters.map { distance($0, approximate: camp.isApproximate) },
                place.flatMap { qualifier(for: $0, now: input.now) }.map(lowercasedLead)
                    ?? lowercasedLead(joined([step.detail, step.advisory.map(lowercasedLead)])),
            ]),
            artwork: .lamp(symbol: place?.symbolName ?? PlaceKind.camp.symbolName),
            action: destination(place: place, saved: saved, origin: input.origin).map(CarPlayAction.go) ?? .none
        )
    }

    /// The phone's words for how far an idea is (Today's poster line): "12 min drive" when
    /// Maps has timed it, "about 40 min away" as an estimate, "right here", or "roughly 12
    /// km away" for a pin whose position is approximate. "From Wānaka" when planning.
    /// `roadMinutes` is the offline estimate by road, round the harbours and over the passes.
    static func driveWords(
        meters: Double, isApproximate: Bool, exactMinutes: Int?, roadMinutes: Int? = nil, planningTown: String?
    ) -> String {
        let away = planningTown.map { "from \($0)" } ?? "away"
        if isApproximate { return "roughly \(Format.distance(meters)) \(away)" }
        if meters < 400 { return planningTown.map { "in \($0)" } ?? "right here" }
        if let exactMinutes { return "\(Format.duration(minutes: exactMinutes)) drive" }
        let minutes = Format.roundedDriveMinutes(roadMinutes ?? Geo.roughDriveMinutes(distanceMeters: meters))
        return "about \(Format.span(minutes: minutes)) \(away)"
    }

    /// "Te Aro" for "Drinking water, Te Aro"; a real name stays whole.
    static func shortName(_ place: Place) -> String {
        let kind = "\(place.kind.displayName), "
        return place.name.hasPrefix(kind) ? String(place.name.dropFirst(kind.count)) : place.name
    }

    /// Where choosing a place or saved thing sends him: nil for a pin with nowhere to go.
    static func destination(place: Place?, saved: SavedItem?, origin: Coordinate?) -> CarPlayDestination? {
        if let place {
            return .place(place, distanceMeters: origin.map { Geo.distance($0, place.coordinate) } ?? 0)
        }
        guard let saved, Directions.isAvailable(for: saved) else { return nil }
        let meters = origin.flatMap { origin in saved.coordinate.map { Geo.distance(origin, $0) } }
        return .saved(saved, distanceMeters: meters ?? 0)
    }

    // MARK: Saved

    /// Saved places and pins within 50 km, nearest first. A pin whose position is
    /// approximate reads "about 3 km".
    static func saved(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        let items = input.saved.hits.map { hit in
            CarPlayItem(
                text: hit.item.name,
                detail: joined([distance(hit.distanceMeters, approximate: hit.item.isApproximate), hit.item.subtitle]),
                artwork: hit.item.place.map { tile(for: $0, photoIDs: input.photoIDs) } ?? .spot(symbol: hit.item.symbol),
                action: !Directions.isAvailable(for: hit.item) ? .none : .go(.saved(hit.item, distanceMeters: hit.distanceMeters))
            )
        }
        var list = CarPlayList(sections: items.isEmpty ? [] : [CarPlaySection(items: items)])
        if items.isEmpty {
            let within = Format.distance(input.saved.radius)
            if let beyond = input.saved.nearestBeyond {
                list.emptyTitle = "Nothing saved within \(within)"
                list.emptySubtitle = "The nearest is \(Format.distance(beyond)) away."
            } else {
                list.emptyTitle = "Nothing saved yet"
                list.emptySubtitle = "Places you save in Sally show here, nearest first."
            }
        }
        return list.limited(to: limits.capped())
    }

    // MARK: Find

    /// The eight categories, the four essentials then the top-ups, each with its best answer
    /// from here ("Snap Fitness Taupō, 2.4 km"); then things to see by kind, each with the
    /// best of its kind ("Huka Falls, 4.2 km"). Things to see come last: if a car cuts the
    /// list to 12 while driving, it is the last kinds of sight that go, never a need.
    ///
    /// An unnamed top-up is called after its kind, which the row above already says, so only
    /// where it is remains: "Te Aro, 150 m" under "Drinking water".
    static func find(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        let ready = input.status == .ready
        func item(_ category: PlaceCategory) -> CarPlayItem {
            var detail: String?
            if ready {
                detail = input.hits(for: category).first.map { joined([shortName($0.place), Format.distance($0.distanceMeters)]) }
                    ?? Essential.nothingNearby
            }
            return CarPlayItem(
                text: category.title, detail: detail, artwork: .spot(symbol: category.pictogram),
                action: .category(category), showsDisclosure: true
            )
        }
        let essentials = PlaceCategory.allCases.filter { $0.essential != nil }
        let topUps = PlaceCategory.allCases.filter { $0.topUp != nil }
        var sections = [
            CarPlaySection(items: essentials.map(item)),
            CarPlaySection(header: "Top-ups", items: topUps.map(item)),
        ]
        if ready, let sights = input.sights, !sights.isEmpty {
            sections.append(CarPlaySection(header: "Things to see", items: sights.compactMap { kind in
                guard let best = kind.hits.first else { return nil }
                return CarPlayItem(
                    text: kind.kind.pluralName,
                    detail: joined([best.place.name, Format.distance(best.distanceMeters)]),
                    artwork: .spot(symbol: kind.kind.symbolName),
                    action: .sights(kind.kind), showsDisclosure: true
                )
            }))
        }
        return CarPlayList(sections: sections).limited(to: limits)
    }

    /// One category's ranked list, best first, under a header saying how it is ordered
    /// ("Free first, then nearest"). Rows: the name, then "2.4 km, open until 9 pm".
    static func category(_ category: PlaceCategory, _ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        let items = input.hits(for: category).map { hit in
            CarPlayItem(
                text: hit.place.name,
                detail: joined([Format.distance(hit.distanceMeters), qualifier(for: hit.place, now: input.now).map(lowercasedLead)]),
                artwork: tile(for: hit.place, photoIDs: input.photoIDs),
                action: .go(.place(hit.place, distanceMeters: hit.distanceMeters))
            )
        }
        guard !items.isEmpty else {
            return CarPlayList(emptyTitle: Essential.nothingNearby)
        }
        let header = category.orderDescription(.sally, profile: input.profile)
        return CarPlayList(sections: [CarPlaySection(header: header, items: items)]).limited(to: limits.capped())
    }

    /// The best things of one kind near here, under "Best first, within about an hour's
    /// drive". Rows: "Huka Falls" over "4.2 km, 11 m drop"; a walk or sight says what sort
    /// it is first ("Short walk", "Museum").
    static func sights(_ kind: PlaceKind, _ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        guard let sights = input.sights else { return statusList(.readingData) }
        guard let found = sights.first(where: { $0.kind == kind }), !found.hits.isEmpty else {
            return CarPlayList(emptyTitle: Essential.nothingNearby)
        }
        let items = found.hits.map { hit in
            let label = hit.place.discoveryLabel
            return CarPlayItem(
                text: hit.place.name,
                detail: joined([
                    label == kind.displayName ? nil : label,
                    Format.distance(hit.distanceMeters),
                    hit.place.discoveryFact.map(lowercasedLead),
                ]),
                artwork: tile(for: hit.place, photoIDs: input.photoIDs),
                action: .go(.place(hit.place, distanceMeters: hit.distanceMeters))
            )
        }
        let header = "Best first, \(found.reach.phrase)"
        return CarPlayList(sections: [CarPlaySection(header: header, items: items)]).limited(to: limits.capped())
    }

    // MARK: Shared

    /// The one most useful word after the distance, as on the phone's rows:
    /// - camps: cost and type, "Free", "DOC, $15", "Holiday park", and "check the signs on
    ///   site" wherever the phone says it;
    /// - fuel: the brand tier, "Discount brand" (never anything that looks like a price), or
    ///   "Truck stop, check payment" where that applies, since it decides whether to go;
    /// - a sight reached through Saved: what it is, "Waterfall";
    /// - everything else: open status in SallyCore's words, "Open until 9 pm", or nothing
    ///   when the hours are unknown.
    static func qualifier(for place: Place, now: Date) -> String? {
        if let camp = place.camp { return joined([camp.shortCostAndType, place.campAdvisory.map(lowercasedLead)]) }
        if let fuel = place.fuel { return fuel.truckStop == true ? FuelInfo.truckStopCaveat : fuel.tier.displayName }
        if place.kind.isDiscovery { return place.kind.displayName }
        let status = place.usableStatus(at: now)
        return status.tone(at: now) == .unknown ? nil : Format.status(status, now: now)
    }

    /// A place's row image, as the phone's `PlaceTile` draws it: its photo when Sally has
    /// one, otherwise its pictogram on an ink spot.
    static func tile(for place: Place, photoIDs: Set<String>) -> CarPlayArtwork {
        let symbol = place.kind.isDiscovery ? place.discoverySymbol : place.symbolName
        return photoIDs.contains(place.id) ? .photo(placeID: place.id, symbol: symbol) : .spot(symbol: symbol)
    }

    /// A fragment that follows a comma, lower-cased where that reads naturally: "Open 24
    /// hours" becomes "open 24 hours", "Holiday park" becomes "holiday park". A leading
    /// acronym or name stays as it is ("DOC, $15", "NZMCA").
    static func lowercasedLead(_ text: String) -> String { Phrase.lowercasedLead(text) }

    /// "2.4 km", or "about 3 km" for an approximate position.
    static func distance(_ meters: Double, approximate: Bool) -> String {
        approximate ? "about \(Format.distance(meters))" : Format.distance(meters)
    }

    /// What every list shows while it cannot show places yet.
    static func statusList(_ status: CarPlayInput.Status) -> CarPlayList {
        switch status {
        case .ready:
            CarPlayList()
        case .readingData:
            CarPlayList(emptyTitle: "Working out what is near", showsSpinnerWhileEmpty: true)
        case .needsPermission:
            CarPlayList(emptyTitle: "Open Sally on your iPhone", emptySubtitle: "Allow location there, then Sally shows what is nearest.")
        case .findingLocation:
            CarPlayList(emptyTitle: "Finding where you are", showsSpinnerWhileEmpty: true)
        case .noFix:
            CarPlayList(emptyTitle: "No location yet", emptySubtitle: "Sally will show what is nearest as soon as it has a fix.")
        case .locationOff:
            CarPlayList(emptyTitle: "Location is off for Sally", emptySubtitle: "Sally shows what is nearest once it can see where you are.")
        case .dataMissing:
            CarPlayList(emptyTitle: "Places are missing", emptySubtitle: "This build has no place data.")
        }
    }

    static func joined(_ parts: [String?]) -> String { Phrase.list(parts) }
}

nonisolated extension CarPlayInput.Status {
    /// The waiting status when there is no origin: location off, permission still to be
    /// answered on the phone, no fix after a long wait, or still finding one.
    static func waiting(isBlocked: Bool, awaitingPermission: Bool, waitedLong: Bool) -> Self {
        if isBlocked { return .locationOff }
        if awaitingPermission { return .needsPermission }
        return waitedLong ? .noFix : .findingLocation
    }
}

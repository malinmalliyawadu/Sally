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
}

/// The image at the leading edge of a row.
nonisolated enum CarPlayArtwork: Hashable, Sendable {
    /// A blue motorist-services tile with a white keyline and pictogram, like `ServiceTile`.
    case serviceTile(symbol: String)
    /// A brown scenic tile, like `ScenicTile`, for things worth seeing.
    case scenicTile(symbol: String)
    /// A plain pictogram in the legend colour, for rows that are not a service (Tonight).
    case glyph(symbol: String)
}

nonisolated struct CarPlayItem: Hashable, Sendable {
    var text: String
    var detail: String?
    var artwork: CarPlayArtwork?
    var action: CarPlayAction = .none
    /// A chevron, for rows that open another list.
    var showsDisclosure = false

    var isEnabled: Bool { action != .none }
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

    /// Where answers are measured from, for the Now header.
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

    var status: Status
    var now: Date
    var origin: Coordinate?
    var area: Area?
    /// Ranked answers per essential, best first.
    var answers: [Essential: [PlaceHit]] = [:]
    /// Nearest first per top-up.
    var topUps: [TopUp: [PlaceHit]] = [:]
    var saved = Saved()
    /// Discover's picks, as the phone's Discover tab shows them. Nil until worked out.
    var discover: Discover?

    struct Discover: Sendable {
        /// The board: the few things most worth pulling over for, here and now.
        var board: [DiscoverPick] = []
        /// More of each kind, headed "Walks", "Waterfalls".
        var sections: [(header: String, picks: [DiscoverPick])] = []
        /// "within 25 km", or wider when there was little close by.
        var reachPhrase = DiscoverReach.around.phrase
    }
    var profile = TravelProfile()
    var sun: SunTimes?

    func hits(for category: PlaceCategory) -> [PlaceHit] {
        if let essential = category.essential { return answers[essential] ?? [] }
        return topUps[category.topUp!] ?? []
    }
}

nonisolated enum CarPlayContent {
    /// Separates the parts of a row's second line, as the phone does: "Shower, 1.9 km,
    /// open 24 hours".
    static let separator = ", "

    // MARK: Now

    /// The four answers, then Tonight.
    ///
    /// Each answer row: the place name, then "Shower, 2.4 km, open 24 hours". With no
    /// answer anywhere the row reads "Shower" and "Nothing nearby" and cannot be chosen.
    /// Tonight reads "Dark in 1 h 38 min" over "Sunset 8:47 pm" and opens Sleep.
    static func now(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        let answers = Essential.allCases.map { essential -> CarPlayItem in
            let artwork = CarPlayArtwork.serviceTile(symbol: essential.symbolName)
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
        if let sun = input.sun {
            let tonight = TonightWords(sun, now: input.now)
            sections.append(CarPlaySection(header: "Tonight", items: [
                CarPlayItem(
                    text: tonight.headline, detail: tonight.subline, artwork: .glyph(symbol: tonight.symbol),
                    action: .category(.sleep), showsDisclosure: true
                ),
            ]))
        }
        return CarPlayList(sections: sections).limited(to: limits)
    }

    /// "Near Taupō", or "Planning around Taupō" when the phone is planning ahead.
    static func areaHeader(_ area: CarPlayInput.Area?) -> String? {
        switch area {
        case .near(let town): "Near \(town)"
        case .planning(let town): "Planning around \(town)"
        case .lastKnown(let town): "Last known, near \(town)"
        case nil: nil
        }
    }

    // MARK: Saved

    /// Discover, as on the phone: the board's picks under "Worth a stop", then more of each
    /// kind. Rows: "Huka Falls" over "Waterfall, 4.2 km", then the list it is on.
    static func discover(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        guard let discover = input.discover else { return statusList(.readingData) }
        func item(_ pick: DiscoverPick) -> CarPlayItem {
            CarPlayItem(
                text: pick.place.name,
                detail: joined([pick.place.discoveryLabel, Format.distance(pick.hit.distanceMeters), pick.listNote.map(lowercasedLead)]),
                artwork: .tile(for: pick.place),
                action: .go(.place(pick.place, distanceMeters: pick.hit.distanceMeters))
            )
        }
        var sections: [CarPlaySection] = []
        if !discover.board.isEmpty {
            sections.append(CarPlaySection(header: "Worth a stop", items: discover.board.map(item)))
        }
        sections += discover.sections.map { CarPlaySection(header: $0.header, items: $0.picks.map(item)) }
        guard !sections.isEmpty else {
            return CarPlayList(emptyTitle: "Nothing to see \(discover.reachPhrase)")
        }
        return CarPlayList(sections: sections).limited(to: limits)
    }

    /// Saved places and pins within 50 km, nearest first. A pin whose position is
    /// approximate reads "about 3 km".
    static func saved(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        let items = input.saved.hits.map { hit in
            CarPlayItem(
                text: hit.item.name,
                detail: joined([distance(hit.distanceMeters, approximate: hit.item.isApproximate), hit.item.subtitle]),
                artwork: hit.item.place.map(CarPlayArtwork.tile(for:)) ?? .serviceTile(symbol: hit.item.symbol),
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

    /// The eight categories: the four essentials, then the top-ups. Each shows its best
    /// answer from here, "Snap Fitness Taupō, 2.4 km".
    static func find(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        func item(_ category: PlaceCategory) -> CarPlayItem {
            var detail: String?
            if input.status == .ready {
                detail = input.hits(for: category).first.map { joined([$0.place.name, Format.distance($0.distanceMeters)]) }
                    ?? Essential.nothingNearby
            }
            return CarPlayItem(
                text: category.title, detail: detail, artwork: .serviceTile(symbol: category.pictogram),
                action: .category(category), showsDisclosure: true
            )
        }
        let essentials = PlaceCategory.allCases.filter { $0.essential != nil }
        let topUps = PlaceCategory.allCases.filter { $0.topUp != nil }
        return CarPlayList(sections: [
            CarPlaySection(items: essentials.map(item)),
            CarPlaySection(header: "Top-ups", items: topUps.map(item)),
        ]).limited(to: limits)
    }

    /// One category's ranked list, best first, under a header saying how it is ordered
    /// ("Free first, then nearest"). Rows: the name, then "2.4 km, open until 9 pm".
    static func category(_ category: PlaceCategory, _ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        let items = input.hits(for: category).map { hit in
            CarPlayItem(
                text: hit.place.name,
                detail: joined([Format.distance(hit.distanceMeters), qualifier(for: hit.place, now: input.now).map(lowercasedLead)]),
                artwork: .tile(for: hit.place),
                action: .go(.place(hit.place, distanceMeters: hit.distanceMeters))
            )
        }
        guard !items.isEmpty else {
            return CarPlayList(emptyTitle: Essential.nothingNearby)
        }
        let header = category.orderDescription(.sally, profile: input.profile)
        return CarPlayList(sections: [CarPlaySection(header: header, items: items)]).limited(to: limits.capped())
    }

    // MARK: Shared

    /// The one most useful word after the distance, as on the phone's sign board:
    /// - camps: cost and type, "Free", "DOC, $15", "Holiday park";
    /// - fuel: the brand tier, "Discount brand" (never anything that looks like a price), or
    ///   "Truck stop, check payment" where that applies, since it decides whether to go;
    /// - a sight reached through Saved: what it is, "Waterfall";
    /// - everything else: open status in SallyCore's words, "Open until 9 pm", or nothing
    ///   when the hours are unknown.
    static func qualifier(for place: Place, now: Date) -> String? {
        if let camp = place.camp { return camp.shortCostAndType }
        if let fuel = place.fuel { return fuel.truckStop == true ? FuelInfo.truckStopCaveat : fuel.tier.displayName }
        if place.kind.isDiscovery { return place.kind.displayName }
        let status = place.usableStatus(at: now)
        return status.tone(at: now) == .unknown ? nil : Format.status(status, now: now)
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
            CarPlayList(emptyTitle: "Reading the signs", showsSpinnerWhileEmpty: true)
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

nonisolated extension CarPlayArtwork {
    /// The place's sign tile: brown with its scenic pictogram for things worth seeing, blue
    /// for services, matching the phone's `PlaceTile`.
    static func tile(for place: Place) -> CarPlayArtwork {
        place.kind.isDiscovery ? .scenicTile(symbol: place.discoverySymbol) : .serviceTile(symbol: place.symbolName)
    }
}

nonisolated extension CarPlayInput.Discover {
    init(snapshot: DiscoverSnapshot) {
        board = snapshot.board
        sections = snapshot.sections.map { (header: $0.kind.pluralName, picks: $0.picks) }
        reachPhrase = snapshot.reach.phrase
    }
}

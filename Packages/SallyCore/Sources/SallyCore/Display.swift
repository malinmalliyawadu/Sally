import Foundation

// MARK: - Display names and pictograms
//
// Shared by the phone and CarPlay UIs so both say the same thing. Sentence case, NZ English.
// Symbol names are SF Symbols that exist in SF Symbols 6 and 7 (iOS 18 and 26); the test
// suite checks every one against the system symbol set on macOS.

public extension PlaceKind {
    /// "Gym", "Dump station".
    var displayName: String {
        switch self {
        case .gym: "Gym"
        case .camp: "Camp"
        case .supermarket: "Supermarket"
        case .fuel: "Fuel"
        case .toilet: "Toilet"
        case .shower: "Public shower"
        case .dumpStation: "Dump station"
        case .water: "Drinking water"
        case .walk: "Walk"
        case .viewpoint: "Viewpoint"
        case .waterfall: "Waterfall"
        case .hotPool: "Hot pool"
        case .beach: "Beach"
        case .swimming: "Swimming spot"
        case .sight: "Sight"
        }
    }

    /// "Gyms", "Dump stations".
    var pluralName: String {
        switch self {
        case .gym: "Gyms"
        case .camp: "Camps"
        case .supermarket: "Supermarkets"
        case .fuel: "Fuel stations"
        case .toilet: "Toilets"
        case .shower: "Public showers"
        case .dumpStation: "Dump stations"
        case .water: "Drinking water"
        case .walk: "Walks"
        case .viewpoint: "Viewpoints"
        case .waterfall: "Waterfalls"
        case .hotPool: "Hot pools"
        case .beach: "Beaches"
        case .swimming: "Swimming spots"
        case .sight: "Sights"
        }
    }

    var symbolName: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .camp: "tent.fill"
        case .supermarket: "cart.fill"
        case .fuel: "fuelpump.fill"
        case .toilet: "toilet.fill"
        case .shower: "shower.fill"
        case .dumpStation: "arrow.down.to.line"
        case .water: "drop.fill"
        case .walk: "figure.hiking"
        case .viewpoint: "binoculars.fill"
        case .waterfall: "water.waves"
        case .hotPool: "drop.degreesign.fill"
        case .beach: "beach.umbrella.fill"
        case .swimming: "figure.open.water.swim"
        case .sight: "star.fill"
        }
    }

    /// The top-ups shown alongside the four essentials.
    static var topUps: [PlaceKind] { [.toilet, .shower, .dumpStation, .water] }

    /// The eight kinds in `places.json`: the four essentials' kinds and the four top-ups.
    /// Everything `answers`, `nearest` for Now and the Search browse grid work with.
    static let essentialKinds: [PlaceKind] = [.gym, .camp, .supermarket, .fuel, .toilet, .shower, .dumpStation, .water]

    /// The things worth seeing, in `discover.json`, in the order Discover offers them as filters.
    static let discoveryKindsInOrder: [PlaceKind] = [.walk, .viewpoint, .waterfall, .hotPool, .beach, .swimming, .sight]

    /// The things worth seeing, as a set for queries.
    static let discoveryKinds: Set<PlaceKind> = Set(discoveryKindsInOrder)

    /// One of the eight kinds Sally answers for (essentials and top-ups).
    var isEssential: Bool {
        switch self {
        case .gym, .camp, .supermarket, .fuel, .toilet, .shower, .dumpStation, .water: true
        case .walk, .viewpoint, .waterfall, .hotPool, .beach, .swimming, .sight: false
        }
    }

    /// A thing worth seeing, for Discover.
    var isDiscovery: Bool { !isEssential }
}

public extension Essential {
    /// Tab and sign title: "Shower", "Sleep", "Food", "Diesel".
    var title: String {
        switch self {
        case .shower: "Shower"
        case .sleep: "Sleep"
        case .food: "Food"
        case .diesel: "Diesel"
        }
    }

    /// The question the tab answers, for headers and accessibility.
    var question: String {
        switch self {
        case .shower: "Nearest gym for a shower"
        case .sleep: "Somewhere to sleep"
        case .food: "Nearest supermarket"
        case .diesel: "Diesel nearby"
        }
    }

    var symbolName: String {
        switch self {
        case .shower: "shower.fill"
        case .sleep: "tent.fill"
        case .food: "cart.fill"
        case .diesel: "fuelpump.fill"
        }
    }

    /// Kinds shown on this essential's tab: its primary kind plus related top-ups.
    var relatedKinds: [PlaceKind] {
        switch self {
        case .shower: [.gym, .shower]
        case .sleep: [.camp, .dumpStation, .water, .toilet]
        case .food: [.supermarket]
        case .diesel: [.fuel]
        }
    }

    /// What to say when nothing usable is in range. Gives direction, does not apologise.
    var emptyMessage: String {
        switch self {
        case .shower: "No member gyms nearby. Check memberships in Settings or try public showers."
        case .sleep: "No camps nearby. Try a wider search or plan ahead from a town."
        case .food: "No supermarkets nearby. Plan ahead from a town."
        case .diesel: "No diesel nearby. Plan ahead from a town."
        }
    }
}

public extension Facility {
    var displayName: String {
        switch self {
        case .toilets: "Toilets"
        case .showers: "Showers"
        case .hotShowers: "Hot showers"
        case .drinkingWater: "Drinking water"
        case .dumpStation: "Dump station"
        case .power: "Power"
        case .kitchen: "Kitchen"
        case .laundry: "Laundry"
        case .wifi: "Wi-Fi"
        case .dogsAllowed: "Dogs allowed"
        case .wheelchair: "Wheelchair access"
        case .rubbish: "Rubbish bins"
        }
    }

    var symbolName: String {
        switch self {
        case .toilets: "toilet.fill"
        case .showers: "shower.fill"
        case .hotShowers: "flame.fill"
        case .drinkingWater: "drop.fill"
        case .dumpStation: "arrow.down.to.line"
        case .power: "powerplug.fill"
        case .kitchen: "fork.knife"
        case .laundry: "washer.fill"
        case .wifi: "wifi"
        case .dogsAllowed: "dog.fill"
        case .wheelchair: "figure.roll"
        case .rubbish: "trash.fill"
        }
    }
}

public extension CampType {
    /// "Freedom camping", "DOC campsite", "NZMCA park", "Holiday park", "Campsite".
    var displayName: String {
        switch self {
        case .freedom: "Freedom camping"
        case .doc: "DOC campsite"
        case .nzmca: "NZMCA park"
        case .holidayPark: "Holiday park"
        case .other: "Campsite"
        }
    }

    var symbolName: String {
        switch self {
        case .freedom: "tent.fill"
        case .doc: "leaf.fill"
        case .nzmca: "car.fill"
        case .holidayPark: "house.fill"
        case .other: "tent.fill"
        }
    }
}

public extension CampVenue {
    /// What the place is, said plainly: "Overnight parking", "Motel with van sites".
    var displayName: String {
        switch self {
        case .carPark: "Overnight parking"
        case .motel: "Motel with van sites"
        case .hotel: "Hotel with van sites"
        case .pub: "Pub with van sites"
        case .club: "Club with van sites"
        case .showground: "Showground"
        }
    }

    /// One word for a board's detail line: "Car park", "Motel".
    var shortName: String {
        switch self {
        case .carPark: "Car park"
        case .motel: "Motel"
        case .hotel: "Hotel"
        case .pub: "Pub"
        case .club: "Club"
        case .showground: "Showground"
        }
    }

    var symbolName: String {
        switch self {
        case .carPark: "parkingsign"
        case .motel, .hotel: "bed.double.fill"
        case .pub: "mug.fill"
        case .club: "person.3.fill"
        case .showground: "flag.fill"
        }
    }
}

public extension CampInfo {
    /// What to call this camp: the camp type ("DOC campsite", "Holiday park", "Freedom
    /// camping"), or what the place really is when it is not a campground ("Overnight parking",
    /// "Motel with van sites"). Use this rather than `type.displayName` in rows and details.
    var displayName: String {
        if let venue, type == .other || type == .holidayPark { return venue.displayName }
        return type.displayName
    }

    /// True for places that let vans stay but are not campgrounds and cost money (or may):
    /// paid car parks, motels, hotels, pubs, clubs, showgrounds. A free car park where
    /// freedom camping is allowed is not marginal; it is the classic freedom spot.
    var isMarginal: Bool {
        guard let venue else { return false }
        if venue == .carPark { return fee != .free }
        return true
    }

    /// The price of one night, as a dollar figure ("$15", "$10.50"), when `costText` gives one.
    /// Nil when the text has no price or its first price is for something other than a night
    /// or a person per night: hourly or daytime parking ("$5 per hour"), a donation, power.
    var nightlyPrice: String? {
        costText.flatMap(Self.nightlyPrice(in:))
    }

    /// The nightly dollar figure in free cost text, or nil. See `nightlyPrice`.
    static func nightlyPrice(in text: String) -> String? {
        let lower = text.lowercased()
        guard let match = lower.firstMatch(of: /\$\s?(\d+(?:\.\d{1,2})?)/) else { return nil }
        // Read what the figure is for: the words after it, up to the next price or clause.
        let after = lower[match.range.upperBound...].prefix { $0 != "," && $0 != ";" && $0 != "$" }
        let before = lower[..<match.range.lowerBound].suffix(24)
        let notANight = /hour|\bhr\b|\/h\b|minute|\bmin\b|day ?time|daytime|day parking|donation|koha|power|electricity|shower|dump|key|bond|deposit|week|month|year/
        if after.contains(notANight) || before.contains(/day parking|power|electricity|shower|donation|koha/) { return nil }
        return "$" + String(match.output.1)
    }

    /// The shortest useful cost-and-type words for a camp, for a board's detail line:
    /// "Free", "DOC, $15", "DOC, free", "Holiday park", "Holiday park, $45", "NZMCA, members",
    /// "Car park, $30", "Motel". The price is shown only when it is the price of a night
    /// (see `nightlyPrice`); any other charge is shown as the source gives it
    /// ("Car park, $5 per hour"), never cut to a bare figure that reads as a nightly price.
    var shortCostAndType: String {
        if type == .nzmca { return "NZMCA, members" }
        let typeWord: String? = switch type {
        case .doc: "DOC"
        case .holidayPark: venue?.shortName ?? CampType.holidayPark.displayName
        case .other: venue?.shortName
        case .freedom, .nzmca: nil
        }
        let cost: String? = switch fee {
        case .free: typeWord == nil ? Fee.free.displayName : Fee.free.displayName.lowercased()
        case .paid, .unknown: nightlyPrice ?? costText.flatMap { $0.contains("$") ? $0 : nil }
        }
        let parts = [typeWord, cost].compactMap { $0 }
        return parts.isEmpty ? displayName : parts.joined(separator: ", ")
    }
}

public extension SupermarketTier {
    /// "Supermarket", "Small supermarket", "Specialty food store".
    var displayName: String {
        switch self {
        case .fullRange: "Supermarket"
        case .smallFormat: "Small supermarket"
        case .specialty: "Specialty food store"
        }
    }
}

public extension FuelInfo {
    /// "Truck stop, check payment" for card-fuel and truck stop sites, else nil.
    static let truckStopCaveat = "Truck stop, check payment"
}

public extension Fee {
    /// "Free", "Paid", "Fee unknown".
    var displayName: String {
        switch self {
        case .free: "Free"
        case .paid: "Paid"
        case .unknown: "Fee unknown"
        }
    }
}

public extension FuelTier {
    /// "Discount brand", "Standard brand", "Major brand". About the brand, never a price.
    var displayName: String {
        switch self {
        case .discount: "Discount brand"
        case .standard: "Standard brand"
        case .major: "Major brand"
        }
    }
}

public extension GymChain {
    /// "Snap Fitness", "CityFitness".
    var displayName: String {
        switch self {
        case .snap: "Snap Fitness"
        case .cityFitness: "CityFitness"
        }
    }
}

public extension DataSource {
    /// Attribution line for the place detail screen.
    var attribution: String {
        switch self {
        case .osm: "OpenStreetMap contributors"
        case .doc: "Department of Conservation"
        case .snap: "Snap Fitness"
        case .cityfitness: "CityFitness"
        case .council: "Local council"
        }
    }
}

public extension Place {
    /// Line shown on freedom camps and camps with an unknown fee, because the rules come
    /// from council bylaws and change. Sally never says camping is permitted.
    static let checkSignsAdvisory = "Check the signs on site"

    /// The legal advisory to show under this place, if any.
    var campAdvisory: String? {
        guard kind == .camp, let camp else { return kind == .camp ? Self.checkSignsAdvisory : nil }
        return camp.type == .freedom || camp.fee == .unknown ? Self.checkSignsAdvisory : nil
    }

    /// Only members can use it: NZMCA parks, and gyms (members only by nature).
    var isMembersOnly: Bool {
        if camp?.type == .nzmca { return true }
        return kind == .gym
    }

    /// Only certified self-contained vehicles may stay.
    var isSelfContainedOnly: Bool { camp?.selfContainedOnly == true }

    /// The pictogram for a row: camps by venue when they are not a campground, else by camp
    /// type; everything else by kind.
    var symbolName: String {
        guard let camp else { return kind.symbolName }
        if let venue = camp.venue, camp.type == .other || camp.type == .holidayPark { return venue.symbolName }
        return camp.type.symbolName
    }

    /// Brand when there is one, else the kind: "Snap Fitness", "Gull", "Supermarket".
    var brandOrKind: String { brand ?? gym?.chain.displayName ?? kind.displayName }

    /// One short line under the name, joined with " - ":
    ///
    /// - gym: "Snap Fitness - 24 hours", "CityFitness Simplicity" (no access line when not 24 hours)
    /// - camp: "DOC campsite - $15 per night", "Freedom camping - Free",
    ///   "NZMCA park - Members only", "Overnight parking - $30 per night"
    /// - fuel: "Gull - Discount brand", "Z - Major brand - No diesel",
    ///   "McKeown - Discount brand - Truck stop, check payment"
    /// - supermarket: brand, else the specialty category, else the tier, then locality:
    ///   "PAK'nSAVE - Taupō", "Asian grocer - Te Aro", "Small supermarket - Ōkato"
    /// - others: brand or kind, then locality: "Toilet - Turangi"
    /// - walk: walk type, then time, route and grade: "Short walk - 45 min return, easy",
    ///   "Great Walk - 3-4 days one way, intermediate to expert"
    /// - other discovery kinds: category or kind, then locality: "Lighthouse - Cape Reinga",
    ///   "Waterfall - Taupō"
    var subtitle: String {
        subtitleParts.joined(separator: " - ")
    }

    /// The pieces of `subtitle`, for layouts that style them separately.
    var subtitleParts: [String] {
        switch kind {
        case .gym:
            var parts: [String] = []
            let chain = gym?.chain.displayName ?? brand ?? kind.displayName
            parts.append(gym?.isSimplicity == true ? "\(chain) Simplicity" : chain)
            if gym?.access24h == true { parts.append("24 hours") }
            return parts
        case .camp:
            guard let camp else { return [kind.displayName] + (locality.map { [$0] } ?? []) }
            var parts = [camp.displayName]
            if camp.type == .nzmca {
                parts.append("Members only")
            } else if let cost = camp.costText, !cost.isEmpty {
                parts.append(cost)
            } else if camp.fee != .unknown {
                parts.append(camp.fee.displayName)
            }
            return parts
        case .fuel:
            var parts = [brand ?? kind.displayName]
            if let fuel {
                parts.append(fuel.tier.displayName)
                if fuel.diesel == false { parts.append("No diesel") }
                if fuel.truckStop == true { parts.append(FuelInfo.truckStopCaveat) }
            }
            return parts
        case .supermarket:
            var parts = [brand ?? supermarket?.category ?? supermarket?.tier.displayName ?? kind.displayName]
            if let locality, !locality.isEmpty { parts.append(locality) }
            return parts
        case .toilet, .shower, .dumpStation, .water:
            var parts = [brand ?? kind.displayName]
            if let locality, !locality.isEmpty { parts.append(locality) }
            return parts
        case .walk:
            let walk = sight?.walk
            var parts = [walk?.type?.displayName ?? kind.displayName]
            if let summary = walk?.summary { parts.append(summary) }
            return parts
        case .viewpoint, .waterfall, .hotPool, .beach, .swimming, .sight:
            var parts = [sight?.category ?? kind.displayName]
            if let locality, !locality.isEmpty { parts.append(locality) }
            return parts
        }
    }

    /// Short camp rules for the detail screen: "Self-contained only", "Max 2 nights",
    /// "Booking required", "12 sites".
    var campRules: [String] {
        guard let camp else { return [] }
        var rules: [String] = []
        if camp.selfContainedOnly == true { rules.append("Self-contained only") }
        if let nights = camp.maxStayNights { rules.append(nights == 1 ? "Max 1 night" : "Max \(nights) nights") }
        if camp.bookingRequired == true { rules.append("Booking required") }
        if let sites = camp.sites { rules.append(sites == 1 ? "1 site" : "\(sites) sites") }
        if let category = camp.docCategory, camp.type == .doc { rules.append("\(category) campsite") }
        return rules
    }

    /// One line for "diesel?": "Sells diesel", "Diesel not listed", "No diesel".
    var dieselText: String? {
        guard kind == .fuel else { return nil }
        switch fuel?.diesel {
        case true?: return "Sells diesel"
        case false?: return "No diesel"
        case nil: return "Diesel not listed"
        }
    }

    /// Accessibility label for a row: "Snap Fitness Timaru, gym, 2.4 kilometres north-east".
    func accessibilityLabel(distanceMeters: Double?, bearing: Double? = nil) -> String {
        var parts = [name, kind.displayName.lowercased()]
        if let distanceMeters {
            var d = Format.distanceSpoken(distanceMeters)
            if let bearing { d += " \(Geo.compassWord(bearing))" }
            parts.append(d)
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Discover

public extension WalkDifficulty {
    /// "Easiest", "Easy", "Intermediate", "Advanced", "Expert": DOC's grade names.
    var displayName: String {
        switch self {
        case .easiest: "Easiest"
        case .easy: "Easy"
        case .intermediate: "Intermediate"
        case .advanced: "Advanced"
        case .expert: "Expert"
        }
    }
}

public extension WalkType {
    /// "Short walk", "Day walk", "Multi-day tramp", "Great Walk".
    var displayName: String {
        switch self {
        case .shortWalk: "Short walk"
        case .dayWalk: "Day walk"
        case .multiDay: "Multi-day tramp"
        case .greatWalk: "Great Walk"
        }
    }
}

public extension WalkRoute {
    /// "One way", "Return", "Loop".
    var displayName: String {
        switch self {
        case .oneWay: "One way"
        case .returnTrip: "Return"
        case .loop: "Loop"
        }
    }
}

public extension DogAccess {
    /// "No dogs", "Dogs on a leash", "Dogs under control", "Dogs with a DOC permit".
    var displayName: String {
        switch self {
        case .no: "No dogs"
        case .onLeash: "Dogs on a leash"
        case .underControl: "Dogs under control"
        case .permitOnly: "Dogs with a DOC permit"
        }
    }
}

public extension WalkInfo {
    /// How long it takes, from the parsed range: "45 min", "1 h 30 min", "2-3 h",
    /// "40 min to 1 h", "3-4 days". Falls back to DOC's own words, nil when neither is known.
    var durationSummary: String? {
        if let lo = minDays, let hi = maxDays {
            if lo == hi { return lo == 1 ? "1 day" : "\(lo) days" }
            return "\(lo)-\(hi) days"
        }
        if let lo = minMinutes, let hi = maxMinutes {
            if lo == hi { return Format.span(minutes: lo) }
            if lo % 60 == 0, hi % 60 == 0 { return "\(lo / 60)-\(hi / 60) h" }
            if hi < 60 { return "\(lo)-\(hi) min" }
            return "\(Format.span(minutes: lo)) to \(Format.span(minutes: hi))"
        }
        return durationText
    }

    /// The one line a list row needs: "45 min return, easy", "3-4 days one way, intermediate
    /// to expert", "Loop, easiest". Nil when DOC gives neither time nor grade.
    var summary: String? {
        var first = durationSummary.map { duration -> String in
            guard let route, minMinutes != nil || minDays != nil else { return duration }
            return "\(duration) \(route.displayName.lowercased())"
        }
        if first == nil, let route { first = route.displayName }
        let grade = difficultyText.map { first == nil ? $0 : $0.lowercased() }
        let parts = [first, grade].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "Easy", "Intermediate to expert". Nil when DOC does not grade it.
    var difficultyText: String? {
        guard let difficulty else { return nil }
        guard let maxDifficulty, maxDifficulty != difficulty else { return difficulty.displayName }
        return "\(difficulty.displayName) to \(maxDifficulty.displayName.lowercased())"
    }

    /// "4.8 km", "600 m". Nil when unknown.
    var distanceText: String? {
        distanceMeters.map { Format.distance(Double($0)) }
    }
}

public extension SightInfo {
    /// The Wikipedia article for a "Read more" handoff, or nil.
    var wikipediaURL: URL? {
        guard let wikipedia, let colon = wikipedia.firstIndex(of: ":") else { return nil }
        let language = wikipedia[..<colon]
        let title = wikipedia[wikipedia.index(after: colon)...].replacingOccurrences(of: " ", with: "_")
        guard !language.isEmpty, !title.isEmpty,
              let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["?", "#", "/"]))
        else { return nil }
        return URL(string: "https://\(language).wikipedia.org/wiki/\(encoded)")
    }

    /// The Wikidata item, or nil.
    var wikidataURL: URL? {
        wikidata.flatMap { URL(string: "https://www.wikidata.org/wiki/\($0)") }
    }
}

public extension Place {
    /// Short facts for a discovery place's detail screen, in reading order:
    /// walk: "Great Walk", "3-4 days", "One way", "31 km", "Intermediate to expert", "No dogs";
    /// waterfall: "11 m drop"; any: "Free entry" or "Paid entry" when the source says.
    var sightFacts: [String] {
        guard let sight else { return [] }
        var facts: [String] = []
        if let walk = sight.walk {
            if let type = walk.type { facts.append(type.displayName) }
            if let duration = walk.durationSummary { facts.append(duration) }
            if let route = walk.route { facts.append(route.displayName) }
            if let distance = walk.distanceText { facts.append(distance) }
            if let grade = walk.difficultyText { facts.append(grade) }
            if let dogs = walk.dogs { facts.append(dogs.displayName) }
        }
        if let height = sight.heightMeters { facts.append("\(height) m drop") }
        switch sight.fee {
        case .free?: facts.append("Free entry")
        case .paid?: facts.append("Paid entry")
        case .unknown?, nil: break
        }
        return facts
    }

    /// Notability from 0 to 100, 0 for places without sight details.
    var notability: Int { sight?.notability ?? 0 }
}

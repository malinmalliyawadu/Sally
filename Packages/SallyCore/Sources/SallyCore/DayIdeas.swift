import Foundation

// MARK: - Day ideas

/// One of Malin's own saved things, as `DayIdeas` needs it: a place from the dataset he saved
/// from a detail screen, or one of his pins (Google Maps imports and shares).
public struct SavedSpot: Identifiable, Hashable, Sendable {
    /// Stable id from the app's saved collection.
    public var id: String
    public var name: String
    /// Nil for a pin that is not placed yet; such spots are ignored.
    public var coordinate: Coordinate?
    /// The list that names it ("Want to go", "Favourite places"). Nil for a dataset place
    /// saved in Sally.
    public var listName: String?
    /// True when the position is approximate (decoded from a Google feature id).
    public var isApproximate: Bool
    /// The dataset place, when it is one.
    public var placeID: String?

    public init(
        id: String, name: String, coordinate: Coordinate?, listName: String? = nil,
        isApproximate: Bool = false, placeID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.listName = listName
        self.isApproximate = isApproximate
        self.placeID = placeID
    }

    /// "On your Want to go list", or "Saved" for a dataset place saved in Sally.
    public var listNote: String {
        guard let listName, !listName.isEmpty else { return "Saved" }
        return "On your \(listName) list"
    }
}

/// The weather in a word, when the app has a forecast. Nudges what leads; never stated.
public enum DayWeather: String, CaseIterable, Sendable {
    case clear
    case cloudy
    case wet
    case windy
}

/// One idea for the day: what a travel poster on Today is of, and the plan under it.
public struct DayIdea: Identifiable, Hashable, Sendable {
    /// When the idea is for. Follows the clock and the light at the origin.
    public enum Occasion: String, CaseIterable, Sendable {
        case today
        case thisEvening
        case tonight
        case tomorrow

        /// "Today", "This evening", "Tonight", "Tomorrow".
        public var title: String {
            switch self {
            case .today: "Today"
            case .thisEvening: "This evening"
            case .tonight: "Tonight"
            case .tomorrow: "Tomorrow"
            }
        }
    }

    /// What the poster is of.
    public struct Hero: Hashable, Sendable {
        /// Stable for the place across days: "place:<Place.id>" or "saved:<SavedSpot.id>".
        /// Record it to pass back as `DayIdeas.Context.recentlyShown`.
        public var id: String
        /// The full name.
        public var name: String
        public var coordinate: Coordinate
        public var placeID: String?
        public var savedID: String?
        /// Nil for one of his pins, whose kind is unknown.
        public var kind: PlaceKind?
        /// True for a pin whose position is approximate: distances read "about", and Go
        /// should open the pin's own link rather than this point.
        public var isApproximate: Bool

        public init(
            id: String, name: String, coordinate: Coordinate, placeID: String? = nil, savedID: String? = nil,
            kind: PlaceKind? = nil, isApproximate: Bool = false
        ) {
            self.id = id
            self.name = name
            self.coordinate = coordinate
            self.placeID = placeID
            self.savedID = savedID
            self.kind = kind
            self.isApproximate = isApproximate
        }
    }

    /// One line of the plan under the poster.
    public struct Step: Hashable, Sendable {
        public enum Role: String, Sendable {
            /// The thing itself.
            case main
            /// A second stop close to it.
            case nearby
            /// Where to sleep after.
            case sleep
        }

        public var role: Role
        /// The full name: "Taranaki Falls Track".
        public var name: String
        /// What it is and how long it takes, from data: "2 h loop", "Waterfall, 11 m drop",
        /// "Free, self-contained only".
        public var detail: String?
        /// "Check the signs on site" on freedom camps and camps whose fee is unknown.
        public var advisory: String?
        public var placeID: String?
        public var savedID: String?
        public var coordinate: Coordinate
        public var kind: PlaceKind?
        /// Straight-line distance from the hero, 0 for the main step.
        public var distanceFromHeroMeters: Double
        /// True for a camp the data says must be booked (Catchpool, most Great Walk sites):
        /// say "Book ahead". False when the data says not, or does not say.
        public var bookingRequired: Bool

        public init(
            role: Role, name: String, detail: String?, advisory: String? = nil, placeID: String? = nil,
            savedID: String? = nil, coordinate: Coordinate, kind: PlaceKind?, distanceFromHeroMeters: Double,
            bookingRequired: Bool = false
        ) {
            self.role = role
            self.name = name
            self.detail = detail
            self.advisory = advisory
            self.placeID = placeID
            self.savedID = savedID
            self.coordinate = coordinate
            self.kind = kind
            self.distanceFromHeroMeters = distanceFromHeroMeters
            self.bookingRequired = bookingRequired
        }

        /// "Taranaki Falls Track, 2 h loop".
        public var line: String {
            guard let detail, !detail.isEmpty else { return name }
            return "\(name), \(detail)"
        }
    }

    /// Stable for a hero, an occasion and a day.
    public var id: String
    public var occasion: Occasion
    public var hero: Hero
    /// Short, for two lines at poster size: "Huka Falls", "Tongariro Alpine Crossing".
    public var posterTitle: String
    /// The small line above or below the title, what it is: "Short walk", "Waterfall",
    /// "Hot spring", "Freedom camping", "Saved place".
    public var kindLabel: String
    /// One true line about it, from data: "A 45 min return walk, easy", "A 30 m waterfall
    /// near Taupō", "Free, self-contained only". It may repeat what `kindLabel` says ("Wildlife
    /// near Kelburn" under "Wildlife"); for the line under a subtitle that already shows the
    /// kind, use `leadLine`.
    public var tagline: String
    /// Rough drive time from the origin (see `Geo.roughDriveMinutes`); nil when it is right
    /// here.
    public var driveMinutes: Int?
    /// Straight-line distance from the origin.
    public var distanceMeters: Double
    /// One to three: the thing itself, a second stop close by, where to sleep after.
    public var steps: [Step]
    /// "On your Want to go list", "Saved".
    public var listNote: String?
    /// The list's own name, "Want to go", where a whole sentence does not fit.
    public var listName: String?
    /// The source's own first sentence about it, when there is a short one (DOC writes most):
    /// "Walk through mountain rainforest and past the picturesque Dawson Falls."
    public var blurb: String?
    /// What to do there, led by a fact from the data and never repeating `kindLabel`: "Walk
    /// there and back in 45 min, easy", "Open until 5 pm, free entry", "An 11 m drop, sunset
    /// 8:52 pm", "Free, toilets and drinking water". Nil when the data has nothing to say
    /// beyond the kind (see `leadLine` for what to show then).
    public var whatToDo: String?
    /// "Near Glenorchy": the town the data places it by, when that town is close and by
    /// road. Nil when there is none or the name already says it.
    public var nearLocality: String?

    public init(
        id: String, occasion: Occasion, hero: Hero, posterTitle: String, kindLabel: String, tagline: String,
        driveMinutes: Int?, distanceMeters: Double, steps: [Step], listNote: String?, listName: String? = nil, blurb: String? = nil,
        whatToDo: String? = nil, nearLocality: String? = nil
    ) {
        self.id = id
        self.occasion = occasion
        self.hero = hero
        self.posterTitle = posterTitle
        self.kindLabel = kindLabel
        self.tagline = tagline
        self.driveMinutes = driveMinutes
        self.distanceMeters = distanceMeters
        self.steps = steps
        self.listNote = listNote
        self.listName = listName
        self.blurb = blurb
        self.whatToDo = whatToDo
        self.nearLocality = nearLocality
    }

    /// What a saved pin is called when nothing else is known about it.
    public static let savedPlaceLabel = "Saved place"

    /// "Then Huka Falls, 1.7 km on": the second stop, when there is one.
    public var nearbyLine: String? {
        guard let near = steps.first(where: { $0.role == .nearby }) else { return nil }
        return "Then \(PosterNames.shorten(near.name)), \(Format.distance(near.distanceFromHeroMeters)) on"
    }

    /// The first line under the poster's subtitle (which shows `kindLabel` and the drive):
    /// `whatToDo`, else "On your Want to go list", else the second stop ("Then Huka Falls,
    /// 1.7 km on"), else "Near Glenorchy", else the full name when the poster shortens it,
    /// else `tagline`. Never repeats the kind unless the data holds nothing else at all.
    public var leadLine: String {
        if let line = whatToDo ?? listNote ?? nearbyLine ?? nearLocality { return line }
        return hero.name != posterTitle ? hero.name : tagline
    }

    /// The line under `leadLine`: the first of the list note, the source's own sentence and
    /// the second stop that `leadLine` has not already used. Nil when nothing is left.
    public var leadDetail: String? {
        let lead = leadLine
        return [listNote, blurb, nearbyLine].compactMap { $0 }.first { $0 != lead }
    }

    /// "About 40 min away", "About 2 h 10 min away", "Here", or for an approximate pin
    /// "Roughly 12 km away". The drive is an estimate, and reads as one.
    public var driveText: String {
        if hero.isApproximate { return "Roughly \(Format.distance(distanceMeters)) away" }
        guard let driveMinutes else { return "Here" }
        return "About \(Format.span(minutes: Format.roundedDriveMinutes(driveMinutes))) away"
    }

    /// The sleep step, when there is one.
    public var sleepStep: Step? { steps.first { $0.role == .sleep } }
}

public extension Format {
    /// Drive minutes rounded to what an estimate can honestly claim: to 5 minutes under an
    /// hour, to 10 minutes beyond.
    static func roundedDriveMinutes(_ minutes: Int) -> Int {
        guard minutes > 5 else { return max(1, minutes) }
        let step = minutes < 60 ? 5 : 10
        return Int((Double(minutes) / Double(step)).rounded()) * step
    }
}

/// The engine behind Today: "What today could be". A few ideas, best first, each a place worth
/// the drive that fits the light that is left, with what to do there and where to sleep after.
///
/// Pure and deterministic for a context. The order changes from day to day (seeded by the
/// local date, never by a random number at run time), the same place does not lead two days
/// running, and every word comes from the data.
public enum DayIdeas {
    /// Everything an answer depends on.
    public struct Context: Sendable {
        public var catalog: PlaceCatalog
        public var origin: Coordinate
        public var now: Date
        public var profile: TravelProfile
        /// His saved things. Pins far away cost one distance check each.
        public var saved: [SavedSpot]
        /// Place ids he has been to; they never lead.
        public var visited: Set<String>
        /// Heroes shown on earlier days: `DayIdea.Hero.id` to days ago (1 is yesterday).
        /// Record the first two or three ideas shown each day. A hero shown yesterday does not
        /// lead today, and anything shown in the past week steps back a little.
        public var recentlyShown: [String: Int]
        public var weather: DayWeather?
        /// The towns, to check that "near Glenorchy" is not over a range from the place. Without
        /// them every locality is named.
        public var towns: TownGazetteer?
        public var calendar: Calendar
        /// Place ids with a bundled photo (from the app's photo catalog). A place with a photo
        /// makes a better poster and is helped a little.
        public var photoIDs: Set<String>

        public init(
            catalog: PlaceCatalog, origin: Coordinate, now: Date, profile: TravelProfile = TravelProfile(),
            saved: [SavedSpot] = [], visited: Set<String> = [], recentlyShown: [String: Int] = [:],
            weather: DayWeather? = nil, towns: TownGazetteer? = nil, calendar: Calendar = .newZealand,
            photoIDs: Set<String> = []
        ) {
            self.catalog = catalog
            self.origin = origin
            self.now = now
            self.profile = profile
            self.saved = saved
            self.visited = visited
            self.recentlyShown = recentlyShown
            self.weather = weather
            self.towns = towns
            self.calendar = calendar
            self.photoIDs = photoIDs
        }
    }

    /// Ideas for the context, best first, at most `limit`.
    ///
    /// The clock decides the occasion: with more than four hours of light left the ideas are
    /// for `today`; with under four, things that suit an evening (`thisEvening`); from two and
    /// a half hours before dark the first idea is `tonight`, where to sleep; after dark it is
    /// `tonight` and then `tomorrow`. Empty only when there is nothing honest to offer.
    public static func ideas(from context: Context, limit: Int = 6) -> [DayIdea] {
        guard limit > 0, !context.catalog.isEmpty else { return [] }
        let clock = Clock(context: context)
        var ideas: [DayIdea] = []
        let used = UsedSet()

        var planned: [(Candidate, Plan)] = []
        let room = clock.leadsWithTonight ? limit - 1 : limit
        for plan in clock.plans where planned.count < room {
            let picks = pick(plan: plan, context: context, clock: clock, count: room - planned.count, used: used)
            for candidate in picks {
                planned.append((candidate, plan))
                used.add(candidate.hero)
            }
        }
        // A second stop is never another idea's hero, nor repeated across ideas.
        var taken = Set(planned.compactMap { $0.0.place?.id })
        if clock.leadsWithTonight, let tonight = tonightIdea(context: context, clock: clock, taken: taken) {
            ideas.append(tonight)
            for step in tonight.steps { if let id = step.placeID { taken.insert(id) } }
        }
        for (candidate, plan) in planned {
            let idea = build(candidate, plan: plan, context: context, clock: clock, taken: taken)
            for step in idea.steps where step.role == .nearby { if let id = step.placeID { taken.insert(id) } }
            ideas.append(idea)
        }
        return Array(ideas.prefix(limit))
    }
}

// MARK: - Clock

extension DayIdeas {
    /// One run of picks: what occasion they are for and what the light allows.
    struct Plan {
        let occasion: DayIdea.Occasion
        /// When the outing would start.
        let start: Date
        /// Minutes of usable light from `start` to dark.
        let lightMinutes: Int
        /// True when only things that suit an evening may appear.
        let eveningOnly: Bool
    }

    /// What the clock and the sun at the origin say.
    struct Clock {
        let day: Int
        let sunset: Date?
        let plans: [Plan]
        let leadsWithTonight: Bool
        let calendar: Calendar

        init(context: Context) {
            let now = context.now
            let calendar = context.calendar
            self.calendar = calendar
            let parts = calendar.dateComponents([.year, .month, .day], from: now)
            day = (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
            guard let today = Sun.times(on: now, at: context.origin, calendar: calendar) else {
                sunset = nil
                plans = [Plan(occasion: .today, start: now, lightMinutes: 10 * 60, eveningOnly: false)]
                leadsWithTonight = false
                return
            }
            sunset = today.sunset
            func minutes(_ from: Date, _ to: Date) -> Int { max(0, Int(to.timeIntervalSince(from) / 60)) }
            let tomorrowSun = Sun.times(on: now.addingTimeInterval(86_400), at: context.origin, calendar: calendar) ?? today
            let tomorrowStart = tomorrowSun.sunrise.addingTimeInterval(3_600)
            let tomorrow = Plan(
                occasion: .tomorrow, start: tomorrowStart, lightMinutes: minutes(tomorrowStart, tomorrowSun.dusk),
                eveningOnly: false
            )
            if now < today.sunrise.addingTimeInterval(-3 * 3_600) {
                // The small hours: tonight's bed, then the day ahead.
                let start = today.sunrise.addingTimeInterval(3_600)
                plans = [Plan(occasion: .today, start: start, lightMinutes: minutes(start, today.dusk), eveningOnly: false)]
                leadsWithTonight = true
            } else if now >= today.dusk {
                plans = [tomorrow]
                leadsWithTonight = true
            } else {
                let start = max(now, today.sunrise)
                let left = minutes(start, today.dusk)
                if left > 240 {
                    plans = [Plan(occasion: .today, start: start, lightMinutes: left, eveningOnly: false)]
                    leadsWithTonight = false
                } else {
                    let evening = Plan(occasion: .thisEvening, start: start, lightMinutes: left, eveningOnly: true)
                    leadsWithTonight = left <= 150
                    // Late in the light only a couple of evening things, then tomorrow.
                    plans = left <= 150 ? [evening, tomorrow] : [evening]
                }
            }
        }

        /// Hour of day with fraction, local.
        func hour(of date: Date) -> Double {
            let c = calendar.dateComponents([.hour, .minute], from: date)
            return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        }
    }

    /// Heroes already used in this answer, so no place or stop appears twice.
    final class UsedSet {
        var ids: Set<String> = []
        var coordinates: [Coordinate] = []
        var names: [Set<String>] = []

        func add(_ hero: DayIdea.Hero) {
            ids.insert(hero.id)
            coordinates.append(hero.coordinate)
            names.append(DayIdeas.distinctiveWords(hero.name))
        }

        func overlaps(_ hero: DayIdea.Hero) -> Bool {
            if ids.contains(hero.id) { return true }
            let words = DayIdeas.distinctiveWords(hero.name)
            for (c, w) in zip(coordinates, names) {
                let d = Geo.distance(c, hero.coordinate)
                if d < 1_500 { return true }
                if d < 10_000, !words.isDisjoint(with: w) { return true }
            }
            return false
        }
    }
}

// MARK: - Candidates

extension DayIdeas {
    /// Something that could be an idea, with its score. Higher is better.
    struct Candidate {
        let hero: DayIdea.Hero
        let place: Place?
        let saved: SavedSpot?
        /// Straight-line distance from the origin.
        let distance: Double
        /// Rough drive minutes, through the passes when the straight line crosses the Alps.
        let drive: Int
        /// Quality before the day's shuffle: decides who may lead.
        let quality: Double
        /// Quality less what he has seen lately: decides who may lead.
        let leadQuality: Double
        /// Quality with the day's shuffle and history: decides the order.
        let score: Double
        /// For the spread of kinds: "walk", "longWalk", "waterfall", "sight:Museum" and so on.
        let family: String
        let bearing: Double
        let shownYesterday: Bool
        /// Great Walks and multi-day tramps, used only when little else fits.
        let isFallback: Bool
        /// Its poster would have little to say ("Worth a stop near Picton"): never the lead.
        var isThin = false
        /// It has a line of its own (`Place.dayAction`) or is on his list: it may lead.
        var saysSomething = false
        /// Out in the land (see `Place.isOutInTheLand`), or his own pin.
        var isOutInTheLand = true
        var notability = 0
    }

    /// An indoor or built attraction may lead only when it is this close and this well known
    /// (Te Papa, 92, a few minutes from the city), or on his list.
    static let builtLeadMaxDrive = 20
    static let builtLeadMinNotability = 85
    /// What an indoor or built attraction further than this costs lower down the pager: enough
    /// that a museum an hour away turns up only on a thin day.
    static let builtFarDrive = 45
    static let builtFarPenalty: Double = 30
    /// What any indoor or built attraction short of truly notable costs: the land comes first,
    /// so in a city the museums take turns rather than holding two of the first three.
    static let builtPenalty: Double = 8
    /// What a second indoor or built attraction costs once one is on the pager.
    static let secondBuiltPenalty: Double = 25
    /// What a built sight the data gives no kind costs anywhere: a novelty such as a fence
    /// hung with bras is an aside, not a day.
    static let noveltyPenalty: Double = 25

    /// True when this idea may head the pager on the land rule: out in the land, his own, or
    /// a truly notable sight close by.
    static func mayLeadOnTheLand(_ c: Candidate) -> Bool {
        c.isOutInTheLand || c.saved != nil || (c.drive <= builtLeadMaxDrive && c.notability >= builtLeadMinNotability)
    }

    /// How far ideas may be, straight line: about two hours' drive, or three and a half when
    /// there is little within two.
    static let usualReachMeters: Double = 112_000
    static let wideReachMeters: Double = 190_000

    /// Longest drive for an idea, in minutes: about two hours, three and a half when there is
    /// little within two, and less in the evening.
    static func maxDrive(_ plan: Plan, wide: Bool) -> Int {
        if plan.eveningOnly { return plan.lightMinutes <= 150 ? 40 : 60 }
        return wide ? 215 : 125
    }

    static func pick(plan: Plan, context: Context, clock: Clock, count: Int, used: UsedSet) -> [Candidate] {
        var pool = candidates(plan: plan, context: context, clock: clock, wide: false)
        if pool.filter({ !$0.isFallback }).count < 4 && !plan.eveningOnly {
            pool = candidates(plan: plan, context: context, clock: clock, wide: true)
        }
        pool.removeAll { used.overlaps($0.hero) }
        var regular = pool.filter { !$0.isFallback }
        let fallbacks = pool.filter(\.isFallback)
        // A Great Walk's start only when fewer than three ordinary ideas fit.
        if regular.count < 3 { regular += fallbacks }
        let wanted = plan.occasion == .thisEvening && plan.lightMinutes <= 150 ? min(count, 2) : count
        // A lead must have something to say: a line of its own, his list, or a stop close by.
        // And it is out in the land (see `mayLeadOnTheLand`).
        return spread(regular, count: wanted, day: clock.day, catalog: context.catalog, outInTheLand: mayLeadOnTheLand) { c in
            if c.saysSomething || c.saved != nil { return true }
            guard let place = c.place else { return false }
            return nearbyStep(for: place, plan: plan, context: context, clock: clock, drive: c.drive, taken: []) != nil
        }
    }

    static func candidates(plan: Plan, context: Context, clock: Clock, wide: Bool) -> [Candidate] {
        let origin = context.origin
        let land = Landmass.of(origin)
        let driveLimit = maxDrive(plan, wide: wide)
        let reach = plan.eveningOnly ? 60_000 : (wide ? wideReachMeters : usualReachMeters)
        func drive(to c: Coordinate) -> Int? {
            guard let minutes = Landmass.drivingMinutes(from: origin, to: c) else { return nil }
            return minutes <= driveLimit ? minutes : nil
        }
        let hits = context.catalog.ranked(PlaceKind.discoveryKinds, from: origin, limit: 400, within: reach) { place, distance in
            distance + Double(100 - min(100, max(0, place.notability))) * 1_500
        }
        let nearby = context.catalog.nearest(PlaceKind.discoveryKinds, to: origin, limit: 120, within: 30_000)
        var seen: Set<String> = []
        var places: [PlaceHit] = []
        for hit in hits + nearby where seen.insert(hit.id).inserted { places.append(hit) }

        // His saved things in reach: dataset places by id, pins by name close by.
        let spots = context.saved.compactMap { spot -> (SavedSpot, Coordinate, Double)? in
            guard let c = spot.coordinate, spot.listName != GoogleTakeout.labelledListName else { return nil }
            let d = Geo.distance(origin, c)
            return d <= reach && Landmass.of(c) == land ? (spot, c, d) : nil
        }
        var savedByPlace: [String: SavedSpot] = [:]
        for (spot, _, _) in spots { if let id = spot.placeID { savedByPlace[id] = spot } }
        let pins = spots.filter { $0.0.placeID == nil }.map { (spot: $0.0, coordinate: $0.1, distance: $0.2, words: distinctiveWords($0.0.name)) }
        var matchedPins: Set<String> = []

        var result: [Candidate] = []
        for hit in places {
            let place = hit.place
            guard !context.visited.contains(place.id), let minutes = drive(to: place.coordinate) else { continue }
            var saved = savedByPlace[place.id]
            if saved == nil {
                let words = distinctiveWords(place.name)
                if !words.isEmpty {
                    for pin in pins {
                        let reachForPin: Double = pin.spot.isApproximate ? 3_500 : 1_500
                        guard Geo.distance(pin.coordinate, place.coordinate) <= reachForPin, !pin.words.isEmpty else { continue }
                        if words.isSubset(of: pin.words) || pin.words.isSubset(of: words) {
                            saved = pin.spot
                            matchedPins.insert(pin.spot.id)
                            break
                        }
                    }
                }
            }
            if let c = evaluate(
                place: place, distance: hit.distanceMeters, drive: minutes, saved: saved, plan: plan, context: context, clock: clock
            ) {
                result.append(c)
            }
        }
        for pin in pins where !matchedPins.contains(pin.spot.id) {
            guard let minutes = drive(to: pin.coordinate) else { continue }
            if let c = evaluate(
                pin: pin.spot, coordinate: pin.coordinate, distance: pin.distance, drive: minutes, plan: plan,
                context: context, clock: clock
            ) {
                result.append(c)
            }
        }
        return result
    }

    /// Kinds of sight that are out in the land.
    static let landCategories: Set<String> = [
        "Wildlife", "Lighthouse", "Cave", "Natural feature", "Notable tree", "Geothermal area", "Glowworms",
        "Botanic garden", "Garden", "Geyser", "Rock arch", "Park", "Volcanic feature", "Nature reserve",
    ]

    /// Kinds of sight that usually shut in the late afternoon or run on bookings. Caves count
    /// too (most are toured), whatever their category; see `Place.isDaytimeSight`.
    static let daytimeCategories: Set<String> = [
        "Museum", "Gallery", "Zoo", "Aquarium", "Theme park", "Wildlife", "Geothermal area", "Cave", "Arts centre",
        "Marae", "Family attraction",
    ]

    /// How far from anything a van can reach (a campsite, which in Sally's data are vehicle
    /// accessible, a fuel station or a supermarket) a place can be and still be by road.
    /// Measured on the shipped data: roaded places reach 17.5 km (Hokitika Gorge); Sutherland
    /// Falls (21 km), Cape Brett (18 km), Farewell Spit lighthouse and offshore lights lie beyond.
    static let roadReachMeters: Double = 18_500

    /// True unless the place is far from everything a van can reach: a backcountry waterfall,
    /// a lighthouse on an island, a wreck at sea.
    /// A hot spring or waterfall sitting on a tramping track's own point (Welcome Flat on the
    /// Copland Track) is at a hut, not a road end.
    static func isLikelyByRoad(_ place: Place, catalog: PlaceCatalog) -> Bool {
        if catalog.nearest([.camp, .fuel, .supermarket], to: place.coordinate, limit: 1, within: roadReachMeters).isEmpty {
            return false
        }
        if place.kind != .walk {
            let tracks = catalog.nearest([.walk], to: place.coordinate, limit: 3, within: 300)
            if tracks.contains(where: { $0.place.isOvernightWalk }) { return false }
        }
        return true
    }

    /// True when a walk within 4 km is named for the place: "Kea Point Track" for Kea Point.
    static func hasOwnWalk(_ place: Place, catalog: PlaceCatalog) -> Bool {
        func words(_ name: String) -> Set<String> {
            Set(nameWords(name).filter {
                $0.count >= 3 && !commonWords.contains($0) && !genericExtras.contains($0)
            })
        }
        let own = words(place.name)
        guard !own.isEmpty else { return false }
        return catalog.nearest([.walk], to: place.coordinate, limit: 8, within: 4_000).contains {
            own.isSubset(of: words($0.place.name))
        }
    }

    /// True when a sight's name is its locality's or a town's: a heritage marker called
    /// "Hokitika" or "Pāuanui" is not an outing.
    static func isNamedForATown(_ place: Place, towns: TownGazetteer?) -> Bool {
        if let locality = place.locality, fold(locality) == fold(place.name) { return true }
        return towns?.hasTown(named: place.name) ?? false
    }

    /// True when the data gives a sight no kind, or only "Natural feature": its poster could
    /// say no more than "Worth a stop near Picton".
    static func saysLittle(_ place: Place) -> Bool {
        guard place.kind == .sight else { return false }
        guard let category = place.sight?.category else { return true }
        return category == "Natural feature"
    }

    /// Name words that promise a picture: rocks, arches, boulders, a beach, a lake.
    static let pictureWords: Set<String> = [
        "rock", "rocks", "arch", "boulders", "pinnacles", "cliffs", "cliff", "blowhole", "blowholes", "beach", "bay",
        "lake", "lakes", "falls", "cave", "caves", "glacier", "gorge", "spit", "dunes", "pools", "pool", "springs",
        "crater", "tarn", "bluff", "head", "cape", "island", "volcano", "tree", "kauri",
    ]

    /// True when the name says what to look at ("Elephant Rocks", "Wairere Boulders").
    static func looksThePart(_ place: Place) -> Bool {
        !pictureWords.isDisjoint(with: DayOutRules.words(place.name))
    }

    /// How close a camp, fuel station, supermarket, dump station or town must be for a lookout
    /// or lake to count as by a road.
    static let footOnlyReachMeters: Double = 5_000
    /// Within this of a track's start, a place counts as near its road end.
    static let trackheadReachMeters: Double = 1_500

    /// True for a lookout, lake, waterfall or swimming hole far from anything a van reaches
    /// and beside a named track long enough to get there: Emerald Lakes, on the Tongariro
    /// Alpine Crossing, is a walk, not a drive. Toilets are not counted: tracks have them too.
    static func isFootOnly(_ place: Place, catalog: PlaceCatalog, towns: TownGazetteer? = nil) -> Bool {
        switch place.kind {
        case .viewpoint, .waterfall, .swimming: break
        case .sight where place.sight?.category == "Natural feature": break
        default: return false
        }
        let roadKinds: Set<PlaceKind> = [.camp, .fuel, .supermarket, .dumpStation]
        if !catalog.nearest(roadKinds, to: place.coordinate, limit: 1, within: footOnlyReachMeters).isEmpty { return false }
        if let town = towns?.closest(to: place.coordinate), town.distanceMeters <= footOnlyReachMeters { return false }
        let tracks = catalog.nearest([.walk], to: place.coordinate, limit: 6, within: 8_000)
        // A track's own point is its start, usually a road end: a place right beside one is
        // a short walk from the car (Humboldt Falls, Hokitika Gorge), not a foot-only place.
        guard let closest = tracks.first, closest.distanceMeters >= trackheadReachMeters else { return false }
        return tracks.contains { hit in
            guard let length = hit.place.sight?.walk?.distanceMeters, hit.place.sight?.walk?.minDays == nil else { return false }
            // The track's point is its start: it reaches the place, with room for its bends,
            // if it is long enough.
            return Double(length) >= hit.distanceMeters * 2.5
        }
    }

    /// Kinds that suit an evening: the light, the water, a short stroll.
    static func suitsEvening(_ place: Place) -> Bool {
        switch place.kind {
        case .beach, .viewpoint, .hotPool, .swimming, .waterfall: return true
        case .walk: return (place.walkMinutesThereAndBack ?? 999) <= 90
        case .sight:
            guard let category = place.sight?.category, !place.isDaytimeSight else { return false }
            return ["Lighthouse", "Natural feature", "Notable tree", "Rock arch", "Glowworms", "Botanic garden",
                    "Garden", "Gondola", "Volcanic feature", "Pier", "Park", "Observatory"].contains(category)
        default: return false
        }
    }

    static func evaluate(
        place: Place, distance: Double, drive: Int, saved: SavedSpot?, plan: Plan, context: Context, clock: Clock
    ) -> Candidate? {
        let notability = Double(place.notability)
        guard notability >= 20 || saved != nil else { return nil }
        // Never a place of mourning, a club or an office, saved or not.
        guard place.suitsADayOut else { return nil }
        if saved == nil {
            // "Seals", "Glowworms", "Waterfall Track": a name that only says what it is
            // cannot head a poster.
            if isGenericName(place.name) { return nil }
            // A navigation light on a rock ("Bean Rock", "Tiritiri Light") is not a stop.
            if place.sight?.category == "Lighthouse", !fold(place.name).contains("lighthouse") { return nil }
        }
        // A lookout or waterfall that a named walk leads to ("Kea Point", "McLean Falls") is
        // offered as that walk, which says how long it takes to get there.
        if saved == nil, place.kind == .viewpoint || place.kind == .waterfall, hasOwnWalk(place, catalog: context.catalog) {
            return nil
        }
        // A sight named for its town (a heritage marker called "Hokitika") is not an outing.
        if saved == nil, place.kind == .sight, isNamedForATown(place, towns: context.towns) { return nil }
        // A sight with nothing to say but "Worth a stop near Picton" must be well known, look
        // the part or have a photo; even then it never leads.
        let thin = saved == nil && saysLittle(place)
        let hasPhoto = context.photoIDs.contains(place.id)
        if thin, place.notability < 70, !hasPhoto, !looksThePart(place) { return nil }
        // A lookout or lake reached only on foot (Emerald Lakes) is offered as its track.
        if saved == nil, isFootOnly(place, catalog: context.catalog, towns: context.towns) { return nil }
        let arrive = plan.start.addingTimeInterval(Double(drive) * 60)
        let arriveHour = clock.hour(of: arrive)
        // An idea is for the day: a museum that opens at 10 is still a morning idea. Where the
        // data gives hours, drop only what is shut for the rest of the day or shuts within the
        // hour; one that opens only in the afternoon steps back a little.
        guard let window = place.dayWindow(arriving: arrive, calendar: clock.calendar) else { return nil }
        var score = notability
        if let opens = window.opensAt, clock.hour(of: opens) > 13 { score -= lateOpeningPenalty }
        var family = place.kind.rawValue
        var fallback = false

        if plan.eveningOnly && !suitsEvening(place) { return nil }
        if place.kind == .sight, place.isDaytimeSight {
            if arriveHour > 15.5 { return nil }
            family = "sight:\(place.sight?.category ?? "other")"
        } else if place.kind == .sight {
            family = "sight:\(place.sight?.category ?? "other")"
        }

        if place.kind == .walk {
            if place.isOvernightWalk {
                // Never a day out. Framed as its start, and only when little else fits.
                // A track DOC gives no days for may be timed from its far end: leave it out.
                guard place.sight?.walk?.minDays != nil else { return nil }
                fallback = true
                score -= 25
                family = "overnight"
                if drive + 60 > plan.lightMinutes { return nil }
            } else if let walk = place.walkMinutesThereAndBack {
                if drive + walk + 20 > plan.lightMinutes { return nil }
                if walk >= 360 {
                    // A big alpine day: only from an early start.
                    if plan.occasion == .today && clock.hour(of: plan.start) > 9 { return nil }
                    if plan.occasion != .today && plan.occasion != .tomorrow { return nil }
                    family = "bigDay"
                    score -= 4
                } else if walk > 240 {
                    family = "dayWalk"
                    score -= 4
                } else if walk >= 30 {
                    score += 3
                } else if walk < 15 {
                    score -= 3
                }
            } else {
                score -= 6
            }
            if let hardest = place.sight?.walk?.maxDifficulty ?? place.sight?.walk?.difficulty, hardest >= .advanced {
                score -= notability >= 95 ? 2 : 10
            }
        } else if drive + 30 > plan.lightMinutes {
            return nil
        }

        if plan.eveningOnly {
            switch place.kind {
            case .beach, .viewpoint, .hotPool: score += 6
            case .walk: score += 2
            default: break
            }
            if place.sight?.category == "Glowworms" { score += 8 }
        }
        switch context.weather {
        case .wet?:
            switch place.kind {
            case .viewpoint: score -= 15
            case .beach: score -= 10
            case .hotPool: score += 8
            case .waterfall: score += 4
            case .walk where (place.walkMinutesThereAndBack ?? 0) > 120: score -= 12
            case .sight where place.isDaytimeSight: score += 10
            default: break
            }
        case .windy?:
            if place.kind == .viewpoint || place.kind == .beach { score -= 5 }
        case .clear?, .cloudy?, nil:
            break
        }
        let outInTheLand = place.isOutInTheLand
        if saved == nil, !outInTheLand {
            if drive > builtFarDrive { score -= builtFarPenalty }
            if place.notability < builtLeadMinNotability { score -= builtPenalty }
            if place.kind == .sight, place.sight?.category == nil { score -= noveltyPenalty }
        }
        if saved != nil { score += 20 }
        if hasPhoto { score += 5 }
        // Little to say makes a weaker poster.
        if thin { score -= 6 }

        let hero = DayIdea.Hero(
            id: "place:\(place.id)", name: place.name, coordinate: place.coordinate, placeID: place.id,
            savedID: saved?.id, kind: place.kind, isApproximate: false
        )
        var candidate = finish(
            hero: hero, place: place, saved: saved, distance: distance, drive: drive, base: score,
            family: family, fallback: fallback, context: context, clock: clock
        )
        candidate.isThin = thin
        candidate.isOutInTheLand = outInTheLand
        candidate.notability = place.notability
        candidate.saysSomething = saved != nil
            || place.dayAction(arriving: arrive, evening: plan.occasion == .thisEvening ? clock.sunset : nil, calendar: clock.calendar) != nil
        return candidate
    }

    static func evaluate(
        pin: SavedSpot, coordinate: Coordinate, distance: Double, drive: Int, plan: Plan, context: Context, clock: Clock
    ) -> Candidate? {
        guard !pin.name.isEmpty else { return nil }
        if drive + 45 > plan.lightMinutes { return nil }
        // A pin's kind is unknown, so it stands in the middle of the field, ahead on his say-so.
        var score = 62.0
        if plan.eveningOnly { score -= 12 }
        let hero = DayIdea.Hero(
            id: "saved:\(pin.id)", name: pin.name, coordinate: coordinate, savedID: pin.id, kind: nil,
            isApproximate: pin.isApproximate
        )
        return finish(
            hero: hero, place: nil, saved: pin, distance: distance, drive: drive, base: score, family: "pin",
            fallback: false, context: context, clock: clock
        )
    }

    static func finish(
        hero: DayIdea.Hero, place: Place?, saved: SavedSpot?, distance: Double, drive: Int, base: Double,
        family: String, fallback: Bool, context: Context, clock: Clock
    ) -> Candidate {
        // Worth the drive: the first quarter hour is free, then a point every five minutes.
        let quality = base - max(0, Double(drive - 15)) * 0.2
        let daysAgo = context.recentlyShown[hero.id]
        let seen = daysAgo.map { $0 >= 1 ? max(0, 30 - Double($0 - 1) * 5) : 0 } ?? 0
        let score = quality - seen + (unitNoise(hero.id, clock.day) - 0.5) * 16
        return Candidate(
            hero: hero, place: place, saved: saved, distance: distance, drive: drive, quality: quality,
            leadQuality: quality - seen, score: score,
            family: family, bearing: Geo.bearing(from: context.origin, to: hero.coordinate),
            shownYesterday: daysAgo == 1, isFallback: fallback
        )
    }

    /// A number in 0..<1 fixed for a key and a day: the day's shuffle.
    static func unitNoise(_ key: String, _ day: Int) -> Double {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        hash ^= UInt64(truncatingIfNeeded: day) &* 0x9E37_79B9_7F4A_7C15
        // SplitMix64 finaliser.
        hash = (hash ^ (hash >> 30)) &* 0xBF58_476D_1CE4_E5B9
        hash = (hash ^ (hash >> 27)) &* 0x94D0_49BB_1331_11EB
        hash ^= hash >> 31
        return Double(hash >> 11) / Double(1 << 53)
    }

    // MARK: Spread

    /// What opening only after 1 pm costs: the morning goes elsewhere first.
    static let lateOpeningPenalty: Double = 8

    /// How many may take turns to lead, at most one of each kind.
    static let maxLeaders = 6
    /// How far below the best a leader may be and still take its turn.
    static let leaderSpread: Double = 18
    /// What stepping back for a day costs one of the strongest in the order, and how many of
    /// the best also take days off at random.
    static let restingPenalty: Double = 30
    static let restingPool = 10

    /// The best few with a spread: of kinds, of directions, of near and worth-the-drive, and
    /// never the same stop twice. The lead rotates by day among the strongest few.
    static func spread(
        _ pool: [Candidate], count: Int, day: Int, catalog: PlaceCatalog,
        outInTheLand: (Candidate) -> Bool = { _ in true }, canLead: (Candidate) -> Bool = { _ in true }
    ) -> [Candidate] {
        guard count > 0, !pool.isEmpty else { return [] }
        var roadChecked: [String: Bool] = [:]
        // Checked only for what could be picked: a backcountry waterfall or an offshore light
        // is not a drive.
        func byRoad(_ c: Candidate) -> Bool {
            guard let place = c.place, c.saved == nil else { return true }
            if let known = roadChecked[place.id] { return known }
            let ok = isLikelyByRoad(place, catalog: catalog)
            roadChecked[place.id] = ok
            return ok
        }

        // The lead first: the strongest few by quality less what he saw lately (no daily
        // shuffle), one per kind, none shown yesterday, taken in turn by date. Parked in one
        // place, the lead changes every day and comes back only after others have had a turn.
        let byQuality = pool.sorted {
            $0.leadQuality != $1.leadQuality ? $0.leadQuality > $1.leadQuality : $0.hero.id < $1.hero.id
        }
        // Those with nothing to say ("Near Porirua") lead only when no other can, and so does
        // a museum or attraction away from the land, when nothing out in it is in reach.
        func findLeaders(requiringWords: Bool, requiringLand: Bool) -> [Candidate] {
            var found: [Candidate] = []
            for c in byQuality where !c.shownYesterday && !c.isFallback && !c.isThin {
                if found.count == maxLeaders { break }
                if found.contains(where: { $0.family == c.family || isSameStop($0.hero, c.hero) }) { continue }
                if requiringLand && !outInTheLand(c) { continue }
                if !byRoad(c) { continue }
                if requiringWords && !canLead(c) { continue }
                found.append(c)
            }
            return found
        }
        var leaders = findLeaders(requiringWords: true, requiringLand: true)
        if leaders.isEmpty { leaders = findLeaders(requiringWords: true, requiringLand: false) }
        if leaders.isEmpty { leaders = findLeaders(requiringWords: false, requiringLand: true) }
        if leaders.isEmpty { leaders = findLeaders(requiringWords: false, requiringLand: false) }
        var picks: [Candidate] = []
        // The lead takes its turn among the strongest. Of the others in that group only the
        // next in turn may follow it today; the rest step back, so in a city full of good
        // things (Te Papa, Zealandia, the Botanic Garden) the first three change every morning.
        var restingIDs: Set<String> = []
        if let top = leaders.first?.leadQuality {
            // Those close to the best, and never fewer than three when the third is not far off
            // (a city's great museum may stand well above the land around it).
            var strong = leaders.filter { $0.leadQuality >= top - leaderSpread }
            if strong.count < 3 {
                strong = Array(leaders.prefix(2)) + leaders.dropFirst(2).prefix(1).filter { $0.leadQuality >= top - 35 }
            }
            let turn = dayIndex(day)
            picks.append(strong[turn % strong.count])
            if strong.count >= 3 {
                let companion = strong[(turn + 1) % strong.count].hero.id
                for c in strong where c.hero.id != companion && c.saved == nil { restingIDs.insert(c.hero.id) }
            }
        }
        // And the next best each rest about one day in three, on days drawn from the date, so
        // the third place is not the same one every time the turns come round.
        let leadID = picks.first?.hero.id
        // His own saved places never rest.
        for c in byQuality.prefix(restingPool)
        where c.hero.id != leadID && c.saved == nil && unitNoise("rest:" + c.hero.id, day) < 0.34 {
            restingIDs.insert(c.hero.id)
        }

        var families: [String: Int] = [:]
        for p in picks { families[p.family, default: 0] += 1 }
        func adjusted(_ c: Candidate) -> Double {
            var s = c.score
            if restingIDs.contains(c.hero.id) { s -= restingPenalty }
            s -= Double(families[c.family, default: 0]) * 20
            if !c.isOutInTheLand, picks.contains(where: { !$0.isOutInTheLand }) { s -= secondBuiltPenalty }
            for p in picks where p.distance > 8_000 && c.distance > 8_000 {
                let gap = abs(((p.bearing - c.bearing + 540).truncatingRemainder(dividingBy: 360)) - 180)
                if gap < 25 { s -= 6 }
            }
            if picks.count >= 2 {
                if !picks.contains(where: { $0.drive <= 30 }), c.drive <= 30 { s += 10 }
                if !picks.contains(where: { $0.drive > 45 }), c.drive > 45 { s += 5 }
            }
            return s
        }

        var remaining = pool.sorted { $0.score != $1.score ? $0.score > $1.score : $0.hero.id < $1.hero.id }
        while picks.count < count, !remaining.isEmpty {
            var bestIndex = -1
            var best = -Double.infinity
            for (i, c) in remaining.enumerated() {
                if picks.contains(where: { isSameStop($0.hero, c.hero) }) { continue }
                let s = adjusted(c)
                if s > best { best = s; bestIndex = i }
            }
            guard bestIndex >= 0 else { break }
            let c = remaining.remove(at: bestIndex)
            if !byRoad(c) { continue }
            picks.append(c)
            families[c.family, default: 0] += 1
        }
        return picks
    }

    /// Consecutive whole days from the yyyymmdd key, so rotation steps by one each day.
    static func dayIndex(_ day: Int) -> Int {
        var c = DateComponents()
        c.year = day / 10_000; c.month = day / 100 % 100; c.day = day % 100
        let date = Calendar(identifier: .gregorian).date(from: c) ?? Date(timeIntervalSince1970: 0)
        return max(0, Int(date.timeIntervalSince1970 / 86_400))
    }

    // MARK: Same stop

    /// True when two heroes are one stop seen twice: within 1.5 km of each other (Champagne Pool and Lady Knox Geyser are both Wai-o-Tapu), or sharing a
    /// distinctive name word ("Huka", "Pancake") within 10 km.
    static func isSameStop(_ a: DayIdea.Hero, _ b: DayIdea.Hero) -> Bool {
        let distance = Geo.distance(a.coordinate, b.coordinate)
        if distance < 1_500 { return true }
        guard distance < 10_000 else { return false }
        return !distinctiveWords(a.name).isDisjoint(with: distinctiveWords(b.name))
    }

    /// True when every word of a name is a common word: "Seals", "Glowworms", "Mud Pools".
    static func isGenericName(_ name: String) -> Bool {
        let words = fold(name).split { !$0.isLetter }.map(String.init)
        return !words.isEmpty && words.allSatisfy { commonWords.contains($0) || genericExtras.contains($0) }
    }

    static let genericExtras: Set<String> = [
        "seals", "seal", "colony", "view", "views", "penguin", "penguins", "mud", "worms", "viewpoint", "swimming", "hole", "hut",
        "of", "a", "to", "old", "new", "trig", "outlook", "rock", "tree", "big", "site", "car",
    ]

    static func distinctiveWords(_ name: String) -> Set<String> {
        Set(nameWords(name).filter { $0.count >= 4 && !commonWords.contains($0) })
    }

    static let commonWords: Set<String> = [
        "walk", "walks", "track", "tracks", "falls", "fall", "lookout", "beach", "park", "river", "loop",
        "scenic", "reserve", "the", "and", "pools", "pool", "springs", "spring", "point", "road", "mount",
        "lake", "museum", "gallery", "garden", "gardens", "historic", "valley", "great", "circuit", "trail",
        "from", "return", "summit", "station", "house", "creek", "stream", "island", "north", "south",
        "east", "west", "upper", "lower", "via", "access", "route", "waterfall", "bush", "forest", "bridge",
        "head", "harbour", "cave", "caves", "centre", "memorial", "thermal", "base", "hill", "rocks", "bluff",
        "domain", "lagoon", "gorge", "glow", "worm", "glowworm", "glowworms", "heritage", "short", "side",
        "camp", "campsite", "campground", "holiday", "carpark", "freedom", "camping", "area", "motor",
    ]
}

// MARK: - Building ideas

extension DayIdeas {
    /// True when the place's locality is a town within 40 km in the same drive area, or when
    /// there are no towns to check against.
    static func localityIsNearby(_ place: Place, towns: TownGazetteer?) -> Bool {
        guard let towns, let locality = place.locality, !locality.isEmpty else { return true }
        let named = towns.search(locality, limit: 8).filter { fold($0.name) == fold(locality) }
        guard !named.isEmpty else { return true }
        return named.contains {
            Geo.distance($0.coordinate, place.coordinate) <= 40_000 && Landmass.sameDriveArea($0.coordinate, place.coordinate)
        }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A name's words, folded, with apostrophes dropped so "Jack's Point" and "Jacks Point" match.
    static func nameWords(_ name: String) -> [String] {
        fold(name).replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .split { !$0.isLetter }.map(String.init)
    }

    static func build(_ c: Candidate, plan: Plan, context: Context, clock: Clock, taken: Set<String>) -> DayIdea {
        var steps: [DayIdea.Step] = []
        let title: String
        let label: String
        let tagline: String
        if let place = c.place {
            title = place.posterTitle
            label = place.dayKindLabel
            tagline = c.isFallback
                ? place.overnightTagline
                : place.dayTagline(
                    evening: plan.occasion == .thisEvening ? clock.sunset : nil,
                    nameLocality: localityIsNearby(place, towns: context.towns), calendar: clock.calendar
                )
            steps.append(DayIdea.Step(
                role: .main, name: place.name, detail: place.dayDetail, placeID: place.id, savedID: c.saved?.id,
                coordinate: place.coordinate, kind: place.kind, distanceFromHeroMeters: 0
            ))
            if let near = nearbyStep(for: place, plan: plan, context: context, clock: clock, drive: c.drive, taken: taken) {
                steps.append(near)
            }
        } else {
            title = PosterNames.shorten(c.hero.name)
            label = DayIdea.savedPlaceLabel
            tagline = c.hero.isApproximate ? "Saved in Google Maps, position approximate" : "Saved in Google Maps"
            steps.append(DayIdea.Step(
                role: .main, name: c.hero.name, detail: c.saved?.listName.map { "On \($0)" }, savedID: c.saved?.id,
                coordinate: c.hero.coordinate, kind: nil, distanceFromHeroMeters: 0
            ))
        }
        if let sleep = sleepStep(near: c.hero.coordinate, context: context) {
            steps.append(sleep)
        }
        let arrival = plan.start.addingTimeInterval(Double(c.drive) * 60)
        let whatToDo = c.place.flatMap { place in
            c.isFallback
                ? place.overnightAction
                : place.dayAction(
                    arriving: arrival, evening: plan.occasion == .thisEvening ? clock.sunset : nil, calendar: clock.calendar
                )
        }
        return DayIdea(
            id: "\(plan.occasion.rawValue):\(c.hero.id):\(clock.day)", occasion: plan.occasion, hero: c.hero,
            posterTitle: title, kindLabel: label, tagline: tagline,
            driveMinutes: c.distance < 500 ? nil : c.drive, distanceMeters: c.distance, steps: steps,
            listNote: c.saved?.listNote, listName: c.saved?.listName, blurb: c.place?.dayBlurb, whatToDo: whatToDo,
            nearLocality: c.place.flatMap { place in
                guard localityIsNearby(place, towns: context.towns), let locality = place.locality,
                      !place.nearText.isEmpty else { return nil }
                return "Near \(locality)"
            }
        )
    }

    /// A second stop within a few kilometres of the hero: different, short and worth it.
    static func nearbyStep(
        for hero: Place, plan: Plan, context: Context, clock: Clock, drive: Int, taken: Set<String>
    ) -> DayIdea.Step? {
        let heroWalk = hero.walkMinutesThereAndBack ?? 30
        let spare = plan.lightMinutes - drive - heroWalk
        guard spare >= 60 else { return nil }
        let heroID = DayIdea.Hero(id: "place:\(hero.id)", name: hero.name, coordinate: hero.coordinate)
        let hits = context.catalog.ranked(PlaceKind.discoveryKinds, from: hero.coordinate, limit: 30, within: 6_000) { place, distance in
            distance + Double(100 - place.notability) * 200
        }
        for hit in hits {
            let place = hit.place
            guard place.id != hero.id, place.notability >= 35, !isGenericName(place.name), !context.visited.contains(place.id), !taken.contains(place.id),
                  place.suitsADayOut, Landmass.sameDriveArea(place.coordinate, hero.coordinate) else { continue }
            if saysLittle(place), place.notability < 70, !context.photoIDs.contains(place.id), !looksThePart(place) { continue }
            if place.kind == .sight, isNamedForATown(place, towns: context.towns) { continue }
            if isFootOnly(place, catalog: context.catalog, towns: context.towns) { continue }
            let other = DayIdea.Hero(id: "place:\(place.id)", name: place.name, coordinate: place.coordinate)
            if isSameStop(heroID, other) && hit.distanceMeters < 300 { continue }
            if place.kind == hero.kind && place.kind != .walk && hit.distanceMeters < 600 { continue }
            if plan.eveningOnly && !suitsEvening(place) { continue }
            if place.isOvernightWalk { continue }
            if let walk = place.walkMinutesThereAndBack, walk > min(120, spare - 20) { continue }
            if place.sight?.walk != nil, place.walkMinutesThereAndBack == nil { continue }
            if place.kind == .sight, place.isDaytimeSight {
                let at = plan.start.addingTimeInterval(Double(drive + heroWalk + 15) * 60)
                if clock.hour(of: at) > 15.5 { continue }
            }
            return DayIdea.Step(
                role: .nearby, name: place.name, detail: place.dayDetail, placeID: place.id,
                coordinate: place.coordinate, kind: place.kind, distanceFromHeroMeters: hit.distanceMeters
            )
        }
        return nil
    }

    /// The best camp near a point for this profile, within a sensible detour.
    static func sleepStep(near point: Coordinate, context: Context) -> DayIdea.Step? {
        for radius in [25_000.0, 50_000] {
            let camps = context.catalog.answers(for: .sleep, near: point, profile: context.profile, limit: 6, within: radius)
            if let camp = camps.first(where: { Landmass.sameDriveArea($0.place.coordinate, point) }) {
                return DayIdea.Step(
                    role: .sleep, name: camp.place.name, detail: camp.place.campPhrase, advisory: camp.place.campAdvisory,
                    placeID: camp.place.id, coordinate: camp.place.coordinate, kind: .camp,
                    distanceFromHeroMeters: camp.distanceMeters, bookingRequired: camp.place.camp?.bookingRequired == true
                )
            }
        }
        return nil
    }

    /// Tonight: where to sleep, led by the best camp near the origin.
    static func tonightIdea(context: Context, clock: Clock, taken: Set<String>) -> DayIdea? {
        var best: PlaceHit?
        for radius in [40_000.0, 80_000] {
            best = context.catalog.answers(for: .sleep, near: context.origin, profile: context.profile, limit: 6, within: radius)
                .first { Landmass.sameDriveArea($0.place.coordinate, context.origin) }
            if best != nil { break }
        }
        guard let camp = best else { return nil }
        let place = camp.place
        let hero = DayIdea.Hero(
            id: "place:\(place.id)", name: place.name, coordinate: place.coordinate, placeID: place.id, kind: .camp
        )
        var steps = [DayIdea.Step(
            role: .sleep, name: place.name, detail: place.campPhrase, advisory: place.campAdvisory, placeID: place.id,
            coordinate: place.coordinate, kind: .camp, distanceFromHeroMeters: 0,
            bookingRequired: place.camp?.bookingRequired == true
        )]
        // Something for the last of the light, or water and a dump station for the morning.
        if let sunset = clock.sunset, context.now < sunset {
            let near = context.catalog.ranked([.beach, .viewpoint, .hotPool], from: place.coordinate, limit: 1, within: 4_000) { p, d in
                p.notability >= 30 && p.suitsADayOut && !taken.contains(p.id) && Landmass.sameDriveArea(p.coordinate, place.coordinate)
                    && !isFootOnly(p, catalog: context.catalog, towns: context.towns) ? d : nil
            }.first
            if let near {
                steps.append(DayIdea.Step(
                    role: .nearby, name: near.place.name, detail: near.place.dayDetail, placeID: near.place.id,
                    coordinate: near.place.coordinate, kind: near.place.kind, distanceFromHeroMeters: near.distanceMeters
                ))
            }
        }
        if steps.count == 1, !place.facilities.contains(.dumpStation) {
            if let dump = context.catalog.nearest([.dumpStation], to: place.coordinate, limit: 3, within: 10_000)
                .first(where: { Landmass.sameDriveArea($0.place.coordinate, place.coordinate) }) {
                let says = fold(dump.place.name).contains("dump")
                steps.append(DayIdea.Step(
                    role: .nearby, name: dump.place.name, detail: says ? nil : "Dump station", placeID: dump.place.id,
                    coordinate: dump.place.coordinate, kind: .dumpStation, distanceFromHeroMeters: dump.distanceMeters
                ))
            }
        }
        var tagline = place.tonightTagline
        let kindLabel = place.camp?.displayName ?? PlaceKind.camp.displayName
        // What to do: the camp's facts, never just its kind again, and the sunset.
        var facts: [String] = tagline.lowercased() == kindLabel.lowercased() ? [] : [tagline]
        if let sunset = clock.sunset, context.now < sunset {
            let line = "sunset \(Format.time(sunset, calendar: clock.calendar))"
            tagline += ", \(line)"
            facts.append(line)
        }
        let whatToDo = facts.isEmpty ? nil : ([facts[0].prefix(1).uppercased() + facts[0].dropFirst()] + facts.dropFirst())
            .joined(separator: ", ")
        return DayIdea(
            id: "tonight:\(hero.id):\(clock.day)", occasion: .tonight, hero: hero,
            posterTitle: place.posterTitle, kindLabel: kindLabel,
            tagline: tagline,
            driveMinutes: camp.distanceMeters < 500
                ? nil : Landmass.drivingMinutes(from: context.origin, to: place.coordinate)
                    ?? Geo.roughDriveMinutes(distanceMeters: camp.distanceMeters),
            distanceMeters: camp.distanceMeters, steps: steps,
            listNote: context.saved.first { $0.placeID == place.id }?.listNote, whatToDo: whatToDo
        )
    }
}

// MARK: - Place facts used here

extension Place {
    /// Out in the land: a walk, lookout, waterfall, beach, hot pool or swimming spot, or a
    /// sight that is a garden, a geothermal field, a natural feature, wildlife, a cave, a
    /// lighthouse on its headland. Not a museum, gallery, theme park, historic building or a
    /// sight the data gives no kind, unless its name says it is a rock, a lake or a beach.
    var isOutInTheLand: Bool {
        guard kind == .sight else { return PlaceKind.discoveryKinds.contains(kind) }
        guard let category = sight?.category else { return DayIdeas.looksThePart(self) }
        if DayIdeas.landCategories.contains(category) { return true }
        return category == "Historic site" && DayIdeas.looksThePart(self)
    }

    /// A sight that usually shuts in the late afternoon or runs on tours: museums, galleries,
    /// zoos, wildlife parks, geothermal parks, caves.
    var isDaytimeSight: Bool {
        guard kind == .sight else { return false }
        if let category = sight?.category, DayIdeas.daytimeCategories.contains(category) { return true }
        return sight?.category != "Glowworms" && DayIdeas.fold(name).contains("cave")
    }

    /// Minutes a walk takes on foot, counting the way back on a one-way track. Nil for
    /// multi-day walks and walks DOC does not time.
    var walkMinutesThereAndBack: Int? {
        guard let walk = sight?.walk, walk.minDays == nil else { return nil }
        guard let minutes = walk.maxMinutes ?? walk.minMinutes else { return nil }
        return walk.route == .oneWay ? minutes * 2 : minutes
    }

    /// Multi-day tramps and Great Walks: a night out and a booking, never a day out.
    var isOvernightWalk: Bool {
        guard let walk = sight?.walk else { return false }
        return walk.minDays != nil || walk.type == .multiDay || walk.type == .greatWalk
    }
}

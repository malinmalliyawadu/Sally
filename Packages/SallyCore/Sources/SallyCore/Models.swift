import Foundation

// CONTRACT FILE.
// These types are the schema of `places.json` (written by Tools/pipeline) and the
// vocabulary the app and CarPlay scene are built on. Three teams code against this
// file at once. Add to it if you must, but do not rename or remove anything, and
// keep every JSON key exactly as the property is spelled here.

/// What a place is for. The four essentials are gym, camp, supermarket and fuel; toilet,
/// shower, dump station and water are top-ups shown alongside them (those eight ship in
/// `places.json`, see `PlaceKind.essentialKinds`). The rest are things worth seeing, for the
/// Discover tab, and ship in `discover.json` (see `PlaceKind.discoveryKinds`).
public enum PlaceKind: String, Codable, CaseIterable, Sendable {
    case gym
    case camp
    case supermarket
    case fuel
    case toilet
    case shower
    case dumpStation
    case water
    // Things worth seeing (discover.json).
    case walk        // DOC walks and tramps, from a 10 minute stroll to a Great Walk
    case viewpoint   // lookouts
    case waterfall
    case hotPool     // natural hot springs and hot pool complexes
    case beach       // named beaches
    case swimming    // swimming holes and lake or river swimming spots
    case sight       // museums, lighthouses, caves, glowworms, historic sites, attractions
}

/// The four things Sally answers for. Each maps to one tab on the phone and in CarPlay.
public enum Essential: String, Codable, CaseIterable, Sendable, Identifiable {
    case shower   // gyms Malin is a member of (workout, shower, toilet), plus public showers
    case sleep    // freedom camping, DOC campsites, NZMCA parks, holiday parks
    case food     // supermarkets
    case diesel   // fuel stations that sell diesel

    public var id: String { rawValue }

    /// The primary place kind behind this essential.
    public var primaryKind: PlaceKind {
        switch self {
        case .shower: .gym
        case .sleep: .camp
        case .food: .supermarket
        case .diesel: .fuel
        }
    }
}

public enum DataSource: String, Codable, Sendable {
    case osm          // OpenStreetMap contributors, ODbL
    case doc          // Department of Conservation open data, CC BY 4.0
    case snap         // snapfitness.com/nz club list
    case cityfitness  // cityfitness.co.nz club pages
    case council      // council open data, CC BY 4.0
}

public enum Facility: String, Codable, CaseIterable, Sendable {
    case toilets
    case showers
    case hotShowers
    case drinkingWater
    case dumpStation
    case power
    case kitchen
    case laundry
    case wifi
    case dogsAllowed
    case wheelchair
    case rubbish
}

public enum CampType: String, Codable, CaseIterable, Sendable {
    case freedom      // free, no operator on site; council or roadside
    case doc          // Department of Conservation campsite
    case nzmca        // NZMCA park, members only
    case holidayPark  // commercial campground or holiday park
    case other        // campsite we cannot classify
}

public enum Fee: String, Codable, Sendable {
    case free
    case paid
    case unknown
}

/// What a camp is when it is not a campground: somewhere that lets vans stay the night as a
/// side line. Real options, but not holiday parks, so Sally names them for what they are and
/// ranks them behind proper camps (see `CampRanking`). Nil for campgrounds, DOC sites,
/// freedom spots in reserves and NZMCA parks.
public enum CampVenue: String, Codable, CaseIterable, Sendable {
    case carPark     // a car park that allows overnight vans, often self-contained only
    case motel       // a motel or motor inn with a few powered van sites
    case hotel       // a hotel with van sites
    case pub         // a pub or tavern that lets vans stay
    case club        // a sports, bowling, boat or RSA club that lets vans stay
    case showground  // A&P showgrounds and racecourses
}

public struct CampInfo: Codable, Hashable, Sendable {
    public var type: CampType
    public var fee: Fee
    /// Human readable cost when the source gives one, for example "$15 per night". Leads with
    /// the price of a night when one is known ("$30 per night, day parking $5 per hour"); may
    /// be a day or hourly parking charge when that is all the source says.
    public var costText: String?
    /// True when only certified self-contained vehicles may stay. Nil when unknown.
    public var selfContainedOnly: Bool?
    public var maxStayNights: Int?
    public var bookingRequired: Bool?
    /// DOC category when type is doc: "Basic", "Standard", "Scenic", "Serviced".
    public var docCategory: String?
    /// Number of sites or vehicle spaces, when known.
    public var sites: Int?
    /// Set when the place is not a campground (a car park, a motel with van sites). Nil for
    /// campgrounds and whenever the source does not say.
    public var venue: CampVenue?

    public init(
        type: CampType, fee: Fee, costText: String? = nil, selfContainedOnly: Bool? = nil,
        maxStayNights: Int? = nil, bookingRequired: Bool? = nil, docCategory: String? = nil,
        sites: Int? = nil, venue: CampVenue? = nil
    ) {
        self.type = type
        self.fee = fee
        self.costText = costText
        self.selfContainedOnly = selfContainedOnly
        self.maxStayNights = maxStayNights
        self.bookingRequired = bookingRequired
        self.docCategory = docCategory
        self.sites = sites
        self.venue = venue
    }

    private enum CodingKeys: String, CodingKey {
        case type, fee, costText, selfContainedOnly, maxStayNights, bookingRequired, docCategory, sites, venue
    }

    /// Decodes leniently for the newer fields: a venue this build does not know reads as nil.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(CampType.self, forKey: .type)
        fee = try c.decode(Fee.self, forKey: .fee)
        costText = try c.decodeIfPresent(String.self, forKey: .costText)
        selfContainedOnly = try c.decodeIfPresent(Bool.self, forKey: .selfContainedOnly)
        maxStayNights = try c.decodeIfPresent(Int.self, forKey: .maxStayNights)
        bookingRequired = try c.decodeIfPresent(Bool.self, forKey: .bookingRequired)
        docCategory = try c.decodeIfPresent(String.self, forKey: .docCategory)
        sites = try c.decodeIfPresent(Int.self, forKey: .sites)
        venue = c.lenient(CampVenue.self, forKey: .venue)
    }
}

/// What range a supermarket carries. A property of the brand and format, like `FuelTier`.
public enum SupermarketTier: String, Codable, CaseIterable, Sendable {
    case fullRange    // Woolworths, New World, PAK'nSAVE, FreshChoice, SuperValue
    case smallFormat  // Four Square, Woolworths Metro, New World Metro, On the Spot, independents
    case specialty    // Asian and international grocers, bulk and refill, organic, clearance, delis
}

public struct SupermarketInfo: Codable, Hashable, Sendable {
    public var tier: SupermarketTier
    /// A finer label for a specialty shop, sentence case: "Asian grocer", "Bulk and refill",
    /// "Organic store". Nil for chains and general independents.
    public var category: String?

    public init(tier: SupermarketTier, category: String? = nil) {
        self.tier = tier
        self.category = category
    }

    private enum CodingKeys: String, CodingKey {
        case tier, category
    }

    /// Decodes leniently: a tier this build does not know reads as small format.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tier = c.lenient(SupermarketTier.self, forKey: .tier) ?? .smallFormat
        category = try c.decodeIfPresent(String.self, forKey: .category)
    }
}

/// How a fuel brand usually prices. This is a property of the brand, not a live price.
public enum FuelTier: String, Codable, Sendable {
    case discount  // Gull, Waitomo, NPD, Allied, U-GO, PAK'nSAVE Fuel and similar unmanned sites
    case standard  // G.A.S., Challenge and independents
    case major     // Z, BP, Mobil, Caltex
}

public struct FuelInfo: Codable, Hashable, Sendable {
    /// Nil when the source does not say. Treat nil as "probably" in the UI, never as no.
    public var diesel: Bool?
    public var tier: FuelTier
    /// Pay-at-pump site with no shop.
    public var unmanned: Bool?
    /// A truck stop or card-fuel site (McKeown CardFuel, "Z Truck Stop"): diesel lanes built
    /// for trucks, often fuel cards only. A van can usually fill there but should check how
    /// to pay. Nil when it is an ordinary station.
    public var truckStop: Bool?

    public init(diesel: Bool? = nil, tier: FuelTier, unmanned: Bool? = nil, truckStop: Bool? = nil) {
        self.diesel = diesel
        self.tier = tier
        self.unmanned = unmanned
        self.truckStop = truckStop
    }
}

public enum GymChain: String, Codable, CaseIterable, Sendable {
    case snap
    case cityFitness
}

public struct GymInfo: Codable, Hashable, Sendable {
    public var chain: GymChain
    /// Members can get in at any hour.
    public var access24h: Bool
    /// Hours a person is at the desk, in OSM opening_hours syntax, when known.
    public var staffedHours: String?
    /// CityFitness "Simplicity" studios are a separate membership tier.
    public var isSimplicity: Bool?

    public init(chain: GymChain, access24h: Bool, staffedHours: String? = nil, isSimplicity: Bool? = nil) {
        self.chain = chain
        self.access24h = access24h
        self.staffedHours = staffedHours
        self.isSimplicity = isSimplicity
    }
}

// MARK: - Things worth seeing (discover.json)

/// How hard a walk is, in DOC's track grades from easiest to expert.
public enum WalkDifficulty: String, Codable, CaseIterable, Sendable, Comparable {
    case easiest       // short, well formed, suitable for wheelchairs and buggies
    case easy          // well formed, suitable for most fitness levels
    case intermediate  // some fitness needed, may be steep and rough
    case advanced      // backcountry experience and navigation skills needed
    case expert        // unformed routes, high-level skills and experience needed

    private var rank: Int {
        switch self {
        case .easiest: 0
        case .easy: 1
        case .intermediate: 2
        case .advanced: 3
        case .expert: 4
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// What kind of outing a walk is.
public enum WalkType: String, Codable, CaseIterable, Sendable {
    case shortWalk  // up to about 3 hours
    case dayWalk    // more than 3 hours, back the same day
    case multiDay   // overnight or longer, huts or camping
    case greatWalk  // one of DOC's Great Walks (multi-day, booked)
}

/// How a walk's path runs, which decides what its time means.
public enum WalkRoute: String, Codable, CaseIterable, Sendable {
    case oneWay   // ends somewhere else
    case returnTrip = "return"  // out and back the same way
    case loop     // comes back by a different way
}

/// Dog rules on a walk, from DOC's track data.
public enum DogAccess: String, Codable, CaseIterable, Sendable {
    case no            // no dogs
    case onLeash       // dogs on a leash only
    case underControl  // dogs allowed, under control
    case permitOnly    // dogs only with a DOC (hunting) permit
}

/// Facts about a walk. Times and grades are DOC's; the distance is measured from DOC's track line.
public struct WalkInfo: Codable, Hashable, Sendable {
    public var type: WalkType?
    /// DOC's own words for the time, tidied: "1 hr 30 min one way", "Nov-Apr: 7-8 hr | May-Oct: 9 hr".
    public var durationText: String?
    /// Shortest and longest time in minutes, for walks under a day.
    public var minMinutes: Int?
    public var maxMinutes: Int?
    /// Shortest and longest time in days, for overnight and multi-day walks.
    public var minDays: Int?
    public var maxDays: Int?
    public var route: WalkRoute?
    /// Length of the track line in metres (one way for a one-way track).
    public var distanceMeters: Int?
    /// The easiest grade on the walk; `maxDifficulty` is set when parts are harder.
    public var difficulty: WalkDifficulty?
    public var maxDifficulty: WalkDifficulty?
    /// Nil when DOC does not say.
    public var dogs: DogAccess?

    public init(
        type: WalkType? = nil, durationText: String? = nil, minMinutes: Int? = nil, maxMinutes: Int? = nil,
        minDays: Int? = nil, maxDays: Int? = nil, route: WalkRoute? = nil, distanceMeters: Int? = nil,
        difficulty: WalkDifficulty? = nil, maxDifficulty: WalkDifficulty? = nil, dogs: DogAccess? = nil
    ) {
        self.type = type
        self.durationText = durationText
        self.minMinutes = minMinutes
        self.maxMinutes = maxMinutes
        self.minDays = minDays
        self.maxDays = maxDays
        self.route = route
        self.distanceMeters = distanceMeters
        self.difficulty = difficulty
        self.maxDifficulty = maxDifficulty
        self.dogs = dogs
    }

    private enum CodingKeys: String, CodingKey {
        case type, durationText, minMinutes, maxMinutes, minDays, maxDays, route, distanceMeters
        case difficulty, maxDifficulty, dogs
    }

    /// Decodes leniently: an enum value this build does not know (a walk type added to the
    /// pipeline later, say) reads as nil instead of failing the whole file.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = c.lenient(WalkType.self, forKey: .type)
        durationText = try c.decodeIfPresent(String.self, forKey: .durationText)
        minMinutes = try c.decodeIfPresent(Int.self, forKey: .minMinutes)
        maxMinutes = try c.decodeIfPresent(Int.self, forKey: .maxMinutes)
        minDays = try c.decodeIfPresent(Int.self, forKey: .minDays)
        maxDays = try c.decodeIfPresent(Int.self, forKey: .maxDays)
        route = c.lenient(WalkRoute.self, forKey: .route)
        distanceMeters = try c.decodeIfPresent(Int.self, forKey: .distanceMeters)
        difficulty = c.lenient(WalkDifficulty.self, forKey: .difficulty)
        maxDifficulty = c.lenient(WalkDifficulty.self, forKey: .maxDifficulty)
        dogs = c.lenient(DogAccess.self, forKey: .dogs)
    }
}

/// What makes a Discover place worth the stop. Present only on the discovery kinds.
public struct SightInfo: Codable, Hashable, Sendable {
    /// 0 to 100: how well known and worth seeing it is. See `Tools/pipeline/README.md` for
    /// the formula; `DiscoverRanking` blends it with distance.
    public var notability: Int
    /// A finer label for the kind, sentence case: "Museum", "Lighthouse", "Cave", "Glowworms",
    /// "Historic site", "Hot spring", "Hot pools".
    public var category: String?
    /// One or two sentences from the source, plain text.
    public var summary: String?
    public var walk: WalkInfo?
    /// Waterfall drop in metres, when mapped.
    public var heightMeters: Int?
    /// Free or paid entry, when the source says. Nil when unknown.
    public var fee: Fee?
    /// "<language>:<article title>", for a "Read more" link: "en:Huka Falls".
    public var wikipedia: String?
    /// Wikidata item id: "Q38477".
    public var wikidata: String?

    public init(
        notability: Int, category: String? = nil, summary: String? = nil, walk: WalkInfo? = nil,
        heightMeters: Int? = nil, fee: Fee? = nil, wikipedia: String? = nil, wikidata: String? = nil
    ) {
        self.notability = notability
        self.category = category
        self.summary = summary
        self.walk = walk
        self.heightMeters = heightMeters
        self.fee = fee
        self.wikipedia = wikipedia
        self.wikidata = wikidata
    }

    private enum CodingKeys: String, CodingKey {
        case notability, category, summary, walk, heightMeters, fee, wikipedia, wikidata
    }

    /// Decodes leniently, like `WalkInfo`: an unknown fee value reads as nil.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notability = try c.decode(Int.self, forKey: .notability)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        walk = try c.decodeIfPresent(WalkInfo.self, forKey: .walk)
        heightMeters = try c.decodeIfPresent(Int.self, forKey: .heightMeters)
        fee = c.lenient(Fee.self, forKey: .fee)
        wikipedia = try c.decodeIfPresent(String.self, forKey: .wikipedia)
        wikidata = try c.decodeIfPresent(String.self, forKey: .wikidata)
    }
}

extension KeyedDecodingContainer {
    /// A string-backed enum, or nil when the key is missing, null or holds a value this
    /// build does not know.
    func lenient<T: RawRepresentable & Decodable>(_: T.Type, forKey key: Key) -> T? where T.RawValue == String {
        guard let raw = try? decodeIfPresent(String.self, forKey: key) else { return nil }
        return T(rawValue: raw)
    }
}

public struct Place: Codable, Identifiable, Hashable, Sendable {
    /// Stable across pipeline runs: "<source>:<ref>", for example "osm:n123456",
    /// "snap:2534", "cityfitness:thorndon", "doc:KANIWHAN-CS01". Saved places key on this.
    public let id: String
    public let kind: PlaceKind
    public let name: String
    /// Display brand, normalised: "Snap Fitness", "CityFitness", "PAK'nSAVE", "Gull".
    public let brand: String?
    public let lat: Double
    public let lon: Double
    /// Street address without the town.
    public let address: String?
    /// Suburb or town. In `discover.json`, a remote place falls back to the nearest town
    /// within 40 km, so a walk in the hills still says where it is.
    public let locality: String?
    public let region: String?
    public let phone: String?
    public let website: String?
    /// OSM opening_hours syntax. "24/7" when always open. Nil when unknown.
    public let hours: String?
    /// Sorted, unique.
    public let facilities: [Facility]
    public let camp: CampInfo?
    public let fuel: FuelInfo?
    public let gym: GymInfo?
    /// What makes a discovery kind worth the stop. Nil on the essentials and top-ups.
    public let sight: SightInfo?
    /// Range and kind of shop for a supermarket. Nil on other kinds and in older data.
    public let supermarket: SupermarketInfo?
    /// One or two sentences from the source, plain text.
    public let note: String?
    public let source: DataSource

    public init(
        id: String, kind: PlaceKind, name: String, brand: String? = nil, lat: Double, lon: Double,
        address: String? = nil, locality: String? = nil, region: String? = nil, phone: String? = nil,
        website: String? = nil, hours: String? = nil, facilities: [Facility] = [],
        camp: CampInfo? = nil, fuel: FuelInfo? = nil, gym: GymInfo? = nil, sight: SightInfo? = nil,
        supermarket: SupermarketInfo? = nil, note: String? = nil, source: DataSource
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.brand = brand
        self.lat = lat
        self.lon = lon
        self.address = address
        self.locality = locality
        self.region = region
        self.phone = phone
        self.website = website
        self.hours = hours
        self.facilities = facilities
        self.camp = camp
        self.fuel = fuel
        self.gym = gym
        self.sight = sight
        self.supermarket = supermarket
        self.note = note
        self.source = source
    }

    public var coordinate: Coordinate { Coordinate(lat: lat, lon: lon) }
}

/// Foundation-only coordinate so SallyCore never imports CoreLocation.
public struct Coordinate: Codable, Hashable, Sendable {
    public var lat: Double
    public var lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

/// A town or locality, used for "Near Taupō" labels and for planning around a destination
/// with no signal. Shipped as `towns.json`.
public struct Town: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let lat: Double
    public let lon: Double
    /// "city", "town", "village", "suburb", "hamlet" or "locality".
    public let rank: String
    public let population: Int?
    public let region: String?

    public init(id: String, name: String, lat: Double, lon: Double, rank: String, population: Int? = nil, region: String? = nil) {
        self.id = id
        self.name = name
        self.lat = lat
        self.lon = lon
        self.rank = rank
        self.population = population
        self.region = region
    }

    public var coordinate: Coordinate { Coordinate(lat: lat, lon: lon) }
}

/// Top-level shape of `places.json`.
public struct PlacesFile: Codable, Sendable {
    public var version: Int
    /// ISO 8601 date the pipeline ran.
    public var generated: String
    /// Count of places per source, for the About screen.
    public var counts: [String: Int]
    public var places: [Place]

    public init(version: Int, generated: String, counts: [String: Int], places: [Place]) {
        self.version = version
        self.generated = generated
        self.counts = counts
        self.places = places
    }
}

/// Top-level shape of `towns.json`.
public struct TownsFile: Codable, Sendable {
    public var version: Int
    public var generated: String
    public var towns: [Town]

    public init(version: Int, generated: String, towns: [Town]) {
        self.version = version
        self.generated = generated
        self.towns = towns
    }
}

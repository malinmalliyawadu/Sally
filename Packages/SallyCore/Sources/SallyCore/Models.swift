import Foundation

// CONTRACT FILE.
// These types are the schema of `places.json` (written by Tools/pipeline) and the
// vocabulary the app and CarPlay scene are built on. Three teams code against this
// file at once. Add to it if you must, but do not rename or remove anything, and
// keep every JSON key exactly as the property is spelled here.

/// What a place is for. The four essentials are gym, camp, supermarket and fuel;
/// the rest are top-ups shown alongside them.
public enum PlaceKind: String, Codable, CaseIterable, Sendable {
    case gym
    case camp
    case supermarket
    case fuel
    case toilet
    case shower
    case dumpStation
    case water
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

public struct CampInfo: Codable, Hashable, Sendable {
    public var type: CampType
    public var fee: Fee
    /// Human readable cost when the source gives one, for example "$15 per night".
    public var costText: String?
    /// True when only certified self-contained vehicles may stay. Nil when unknown.
    public var selfContainedOnly: Bool?
    public var maxStayNights: Int?
    public var bookingRequired: Bool?
    /// DOC category when type is doc: "Basic", "Standard", "Scenic", "Serviced".
    public var docCategory: String?
    /// Number of sites or vehicle spaces, when known.
    public var sites: Int?

    public init(
        type: CampType, fee: Fee, costText: String? = nil, selfContainedOnly: Bool? = nil,
        maxStayNights: Int? = nil, bookingRequired: Bool? = nil, docCategory: String? = nil,
        sites: Int? = nil
    ) {
        self.type = type
        self.fee = fee
        self.costText = costText
        self.selfContainedOnly = selfContainedOnly
        self.maxStayNights = maxStayNights
        self.bookingRequired = bookingRequired
        self.docCategory = docCategory
        self.sites = sites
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

    public init(diesel: Bool? = nil, tier: FuelTier, unmanned: Bool? = nil) {
        self.diesel = diesel
        self.tier = tier
        self.unmanned = unmanned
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
    /// Suburb or town.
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
    /// One or two sentences from the source, plain text.
    public let note: String?
    public let source: DataSource

    public init(
        id: String, kind: PlaceKind, name: String, brand: String? = nil, lat: Double, lon: Double,
        address: String? = nil, locality: String? = nil, region: String? = nil, phone: String? = nil,
        website: String? = nil, hours: String? = nil, facilities: [Facility] = [],
        camp: CampInfo? = nil, fuel: FuelInfo? = nil, gym: GymInfo? = nil, note: String? = nil,
        source: DataSource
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

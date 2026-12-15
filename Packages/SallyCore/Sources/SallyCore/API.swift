import Foundation

// CONTRACT FILE.
// Public API of SallyCore. The signatures here are fixed: the app shell and the feature
// screens are written against them while the engine is still being built. The bodies in
// this file are thin placeholders so everything links; the SallyCore owner replaces them
// with real, tested implementations (and may move them into their own files), keeping
// every signature source compatible. Adding new API is fine.

// MARK: - Geometry

public enum Geo {
    /// Great-circle distance in metres.
    public static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = 6_371_000.0
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let la1 = a.lat * .pi / 180
        let la2 = b.lat * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(la1) * cos(la2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from a to b in degrees, 0 = north, clockwise.
    public static func bearing(from a: Coordinate, to b: Coordinate) -> Double {
        let la1 = a.lat * .pi / 180
        let la2 = b.lat * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let y = sin(dLon) * cos(la2)
        let x = cos(la1) * sin(la2) - sin(la1) * cos(la2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    /// "N", "NE", "E" and so on.
    public static func compassPoint(_ bearing: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return points[Int((bearing + 22.5) / 45) % 8]
    }

    /// Rough drive time in minutes for when there is no signal to ask Maps. Straight-line
    /// distance times a winding factor at open-road and town speeds.
    public static func roughDriveMinutes(distanceMeters: Double) -> Int {
        let roadKm = distanceMeters / 1000 * 1.35
        let speed = roadKm < 5 ? 35.0 : (roadKm < 20 ? 55.0 : 75.0)
        return max(1, Int((roadKm / speed * 60).rounded()))
    }
}

// MARK: - Catalog

/// A place together with how far it is from where we asked.
public struct PlaceHit: Identifiable, Hashable, Sendable {
    public let place: Place
    public let distanceMeters: Double

    public var id: String { place.id }

    public init(place: Place, distanceMeters: Double) {
        self.place = place
        self.distanceMeters = distanceMeters
    }
}

/// The whole bundled dataset, held in memory. Immutable and safe to share across actors.
public struct PlaceCatalog: Sendable {
    public let places: [Place]
    public let generated: String
    public let counts: [String: Int]

    public init(places: [Place], generated: String = "", counts: [String: Int] = [:]) {
        self.places = places
        self.generated = generated
        self.counts = counts
    }

    public init(file: PlacesFile) {
        self.init(places: file.places, generated: file.generated, counts: file.counts)
    }

    /// Decodes a `places.json`.
    public static func load(from url: URL) throws -> PlaceCatalog {
        let data = try Data(contentsOf: url)
        return PlaceCatalog(file: try JSONDecoder().decode(PlacesFile.self, from: data))
    }

    public static let empty = PlaceCatalog(places: [])

    public func place(id: String) -> Place? {
        places.first { $0.id == id }
    }

    /// Nearest places of the given kinds, closest first.
    /// - Parameters:
    ///   - within: radius in metres, nil for no limit.
    ///   - matching: extra predicate, for example "sells diesel" or "is a Snap gym".
    public func nearest(
        _ kinds: Set<PlaceKind>,
        to origin: Coordinate,
        limit: Int = 20,
        within: Double? = nil,
        matching: (@Sendable (Place) -> Bool)? = nil
    ) -> [PlaceHit] {
        var hits: [PlaceHit] = []
        for place in places where kinds.contains(place.kind) {
            if let matching, !matching(place) { continue }
            let d = Geo.distance(origin, place.coordinate)
            if let within, d > within { continue }
            hits.append(PlaceHit(place: place, distanceMeters: d))
        }
        hits.sort { $0.distanceMeters < $1.distanceMeters }
        return Array(hits.prefix(limit))
    }
}

// MARK: - Towns

public struct TownGazetteer: Sendable {
    public let towns: [Town]

    public init(towns: [Town]) {
        self.towns = towns
    }

    public static func load(from url: URL) throws -> TownGazetteer {
        let data = try Data(contentsOf: url)
        return TownGazetteer(towns: try JSONDecoder().decode(TownsFile.self, from: data).towns)
    }

    public static let empty = TownGazetteer(towns: [])

    /// The town to name in "Near Taupō". Prefers a real town over a tiny locality when both
    /// are close.
    public func nearest(to origin: Coordinate) -> (town: Town, distanceMeters: Double)? {
        var best: (Town, Double)?
        for town in towns {
            let d = Geo.distance(origin, town.coordinate)
            if best == nil || d < best!.1 { best = (town, d) }
        }
        return best.map { (town: $0.0, distanceMeters: $0.1) }
    }

    /// Towns whose name starts with or contains the query, best match first. Ignores case
    /// and macrons, so "taupo" finds "Taupō".
    public func search(_ query: String, limit: Int = 12) -> [Town] {
        let q = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard !q.isEmpty else { return [] }
        let matches = towns.filter {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q)
        }
        return Array(matches.prefix(limit))
    }
}

// MARK: - Opening hours

public enum OpenStatus: Hashable, Sendable {
    case alwaysOpen
    /// Open now. `closesAt` is nil when the closing time cannot be worked out.
    case open(closesAt: Date?)
    /// Closed now. `opensAt` is nil when the next opening cannot be worked out.
    case closed(opensAt: Date?)
    case unknown

    public var isOpen: Bool? {
        switch self {
        case .alwaysOpen, .open: true
        case .closed: false
        case .unknown: nil
        }
    }
}

/// One day's opening spans in minutes from midnight, for showing a week of hours.
public struct DayHours: Hashable, Sendable {
    /// 1 = Monday ... 7 = Sunday.
    public let weekday: Int
    /// Empty means closed that day. A span may run past 1440 when it closes after midnight.
    public let spans: [ClosedRange<Int>]

    public init(weekday: Int, spans: [ClosedRange<Int>]) {
        self.weekday = weekday
        self.spans = spans
    }
}

/// Parsed OSM `opening_hours` value. Supports the subset NZ data actually uses:
/// "24/7", weekday ranges and lists, multiple time spans, "off"/"closed", "PH" rules
/// (ignored for status), spans past midnight, and ";"-separated rules where later rules
/// override earlier ones.
public struct OpeningHours: Hashable, Sendable {
    public let raw: String
    public let isAlwaysOpen: Bool
    /// Seven entries, Monday first. Nil when the string could not be parsed.
    public let week: [DayHours]?

    public init(_ raw: String) {
        self.raw = raw
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        self.isAlwaysOpen = trimmed == "24/7"
        self.week = nil
    }

    /// Status at a moment, in New Zealand time unless another calendar is passed.
    public func status(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        isAlwaysOpen ? .alwaysOpen : .unknown
    }
}

public extension Calendar {
    /// Gregorian calendar in Pacific/Auckland.
    static var newZealand: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Auckland") ?? .current
        calendar.firstWeekday = 2
        return calendar
    }
}

public extension Place {
    /// Status for the public. For gyms use `memberStatus` instead: members get in after hours.
    func openStatus(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        guard let hours else { return .unknown }
        return OpeningHours(hours).status(at: date, calendar: calendar)
    }

    /// Status for a member with after-hours access.
    func memberStatus(at date: Date, calendar: Calendar = .newZealand) -> OpenStatus {
        if let gym, gym.access24h { return .alwaysOpen }
        return openStatus(at: date, calendar: calendar)
    }
}

// MARK: - Sun

public struct SunTimes: Hashable, Sendable {
    public let sunrise: Date
    public let sunset: Date
    /// End of civil twilight: when it is properly dark.
    public let dusk: Date

    public init(sunrise: Date, sunset: Date, dusk: Date) {
        self.sunrise = sunrise
        self.sunset = sunset
        self.dusk = dusk
    }
}

public enum Sun {
    /// Sunrise, sunset and civil dusk for the local day containing `date` at a coordinate.
    /// Nil in polar day or night, which never happens in New Zealand.
    public static func times(on date: Date, at coordinate: Coordinate, calendar: Calendar = .newZealand) -> SunTimes? {
        nil
    }
}

// MARK: - Formatting

public enum Format {
    /// "850 m", "2.4 km", "11 km", "120 km". Metres round to 50, under 10 km keeps one decimal.
    public static func distance(_ meters: Double) -> String {
        if meters < 950 {
            return "\(max(50, Int((meters / 50).rounded()) * 50)) m"
        }
        let km = meters / 1000
        if km < 10 { return String(format: "%.1f km", km) }
        return "\(Int(km.rounded())) km"
    }

    /// The numeral and its unit separately, for sign-style layouts that set them at
    /// different sizes: ("2.4", "km"), ("850", "m").
    public static func distanceParts(_ meters: Double) -> (value: String, unit: String) {
        let whole = distance(meters)
        let parts = whole.split(separator: " ")
        return (String(parts.first ?? ""), String(parts.last ?? ""))
    }

    /// "8 min", "1 h 05".
    public static func duration(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}

// MARK: - Answers

/// What Malin has and holds, which decides what counts as usable. Stored by the app.
public struct TravelProfile: Codable, Hashable, Sendable {
    public var snapMember: Bool
    public var cityFitnessMember: Bool
    /// CityFitness "Simplicity" studios need their own membership tier.
    public var simplicityAccess: Bool
    public var nzmcaMember: Bool
    /// The van is certified self-contained.
    public var selfContained: Bool

    public init(
        snapMember: Bool = true, cityFitnessMember: Bool = true, simplicityAccess: Bool = false,
        nzmcaMember: Bool = false, selfContained: Bool = false
    ) {
        self.snapMember = snapMember
        self.cityFitnessMember = cityFitnessMember
        self.simplicityAccess = simplicityAccess
        self.nzmcaMember = nzmcaMember
        self.selfContained = selfContained
    }
}

public extension PlaceCatalog {
    /// The ranked answer to one of the four questions: places Malin can actually use,
    /// best first.
    ///
    /// - shower: gyms of the chains he belongs to, nearest first.
    /// - sleep: camps, nearest first. NZMCA parks only for members; sites marked
    ///   self-contained-only are left out unless the van is certified.
    /// - food: supermarkets, nearest first.
    /// - diesel: stations not known to lack diesel. A discount brand outranks a dearer
    ///   one that is only a little closer.
    func answers(
        for essential: Essential,
        near origin: Coordinate,
        profile: TravelProfile,
        limit: Int = 20,
        within: Double? = nil
    ) -> [PlaceHit] {
        switch essential {
        case .shower:
            return nearest([.gym], to: origin, limit: limit, within: within) { place in
                guard let gym = place.gym else { return false }
                switch gym.chain {
                case .snap: return profile.snapMember
                case .cityFitness:
                    if gym.isSimplicity == true { return profile.simplicityAccess }
                    return profile.cityFitnessMember
                }
            }
        case .sleep:
            return nearest([.camp], to: origin, limit: limit, within: within) { place in
                guard let camp = place.camp else { return true }
                if camp.type == .nzmca && !profile.nzmcaMember { return false }
                if camp.selfContainedOnly == true && !profile.selfContained { return false }
                return true
            }
        case .food:
            return nearest([.supermarket], to: origin, limit: limit, within: within)
        case .diesel:
            return nearest([.fuel], to: origin, limit: limit, within: within) { $0.fuel?.diesel != false }
        }
    }
}

import Foundation

// MARK: - Towns

/// Settlement size, from the `Town.rank` string. Ordered smallest first.
public enum TownRank: Int, Comparable, CaseIterable, Sendable {
    case other = 0
    case locality
    case hamlet
    case suburb
    case village
    case town
    case city

    public init(_ rank: String) {
        switch rank.lowercased() {
        case "city": self = .city
        case "town": self = .town
        case "village": self = .village
        case "suburb", "neighbourhood", "neighborhood", "quarter": self = .suburb
        case "hamlet": self = .hamlet
        case "locality", "isolated_dwelling": self = .locality
        default: self = .other
        }
    }

    public static func < (a: TownRank, b: TownRank) -> Bool { a.rawValue < b.rawValue }

    /// How much further away (in metres) a place of this rank may be and still be named
    /// ahead of a city or town. See `TownGazetteer.nearest(to:)`.
    public var namingHandicapMeters: Double {
        switch self {
        case .city, .town: 0
        case .village: 5_000
        case .suburb: 8_000
        case .hamlet, .locality, .other: 15_000
        }
    }
}

public extension Town {
    var townRank: TownRank { TownRank(rank) }
}

public struct TownGazetteer: Sendable {
    public let towns: [Town]

    private let grid: SpatialGrid
    /// Folded (lowercased, macrons and other diacritics removed) names, parallel to `towns`.
    private let foldedNames: [String]
    private let foldedNameSet: Set<String>

    public init(towns: [Town]) {
        self.towns = towns
        grid = SpatialGrid(indices: Array(towns.indices)) { towns[$0].coordinate }
        foldedNames = towns.map { Self.fold($0.name) }
        foldedNameSet = Set(foldedNames)
    }

    /// True when some town has exactly this name, ignoring case and macrons.
    public func hasTown(named name: String) -> Bool {
        foldedNameSet.contains(Self.fold(name))
    }

    public static func load(from url: URL) throws -> TownGazetteer {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return TownGazetteer(towns: try JSONDecoder().decode(TownsFile.self, from: data).towns)
    }

    public static let empty = TownGazetteer(towns: [])

    /// The town to name in "Near Taupō". Prefers a real town over a tiny locality when both
    /// are close.
    ///
    /// The rule: every candidate gets its real distance plus a handicap for its size (see
    /// `TownRank.namingHandicapMeters`): city or town 0 km, village 5 km, suburb 8 km, hamlet,
    /// locality or anything else 15 km. The lowest total wins. So a city or town within 15 km
    /// always wins over a nearer hamlet, a village 1 km away wins over a town 10 km away, and
    /// a suburb wins only when the city centre is more than 8 km further off. Where there is
    /// nothing bigger around, the nearest hamlet is still named. `distanceMeters` is the real
    /// distance to the winner.
    public func nearest(to origin: Coordinate) -> (town: Town, distanceMeters: Double)? {
        let best = grid.search(from: origin, limit: 1, within: nil) { index, distance in
            distance + towns[index].townRank.namingHandicapMeters
        }.first
        return best.map { (town: towns[$0.index], distanceMeters: $0.distance) }
    }

    /// The closest town by plain distance, whatever its size.
    public func closest(to origin: Coordinate) -> (town: Town, distanceMeters: Double)? {
        let best = grid.search(from: origin, limit: 1, within: nil) { _, distance in distance }.first
        return best.map { (town: towns[$0.index], distanceMeters: $0.distance) }
    }

    /// Towns whose name starts with or contains the query, best match first. Ignores case
    /// and macrons, so "taupo" finds "Taupō".
    ///
    /// Order: names that start with the query, then names with a word that starts with it
    /// ("maunganui" in "Mount Maunganui"), then names that merely contain it. Within each
    /// group bigger places come first (city, town, village, suburb, hamlet, locality), then
    /// larger population, then name.
    public func search(_ query: String, limit: Int = 12) -> [Town] {
        let q = Self.fold(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, limit > 0 else { return [] }
        var scored: [(group: Int, index: Int)] = []
        for (i, name) in foldedNames.enumerated() {
            if name.hasPrefix(q) {
                scored.append((0, i))
            } else if let range = name.range(of: q) {
                let before = name[..<range.lowerBound].last
                let atWord = before.map { !$0.isLetter && !$0.isNumber } ?? true
                scored.append((atWord ? 1 : 2, i))
            }
        }
        scored.sort { a, b in
            if a.group != b.group { return a.group < b.group }
            let ta = towns[a.index], tb = towns[b.index]
            if ta.townRank != tb.townRank { return ta.townRank > tb.townRank }
            let pa = ta.population ?? -1, pb = tb.population ?? -1
            if pa != pb { return pa > pb }
            if foldedNames[a.index] != foldedNames[b.index] { return foldedNames[a.index] < foldedNames[b.index] }
            return a.index < b.index
        }
        return scored.prefix(limit).map { towns[$0.index] }
    }

    /// Lowercased with diacritics removed: "Whangārei" becomes "whangarei".
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
    }
}

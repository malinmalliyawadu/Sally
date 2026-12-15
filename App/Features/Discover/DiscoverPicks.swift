import Foundation
import SallyCore

// The thinking behind Discover, kept free of SwiftUI so it can be reasoned about (and tested)
// on its own: how far to look, what the light allows, what to say about a place, and which
// few things lead.

// MARK: - Reach

/// How far Discover looks. Straight-line radii, picked so each roughly matches its words on
/// New Zealand roads.
nonisolated enum DiscoverReach: String, CaseIterable, Identifiable, Sendable {
    case around
    case hour
    case further

    var id: String { rawValue }

    /// Chip title: "Around here", "Within an hour", "Further".
    var title: String {
        switch self {
        case .around: "Around here"
        case .hour: "Within an hour"
        case .further: "Further"
        }
    }

    var radiusMeters: Double {
        switch self {
        case .around: 25_000
        case .hour: 70_000
        case .further: 200_000
        }
    }

    /// For sentences: "within 25 km", "within about an hour's drive".
    var phrase: String {
        switch self {
        case .around: "within 25 km"
        case .hour: "within about an hour's drive"
        case .further: "within 200 km"
        }
    }

    /// The next reach out, for sparse places.
    var wider: DiscoverReach? {
        switch self {
        case .around: .hour
        case .hour: .further
        case .further: nil
        }
    }
}

// MARK: - Daylight

/// What the light allows from now, which decides what can lead. Worked out from the sun at
/// the origin, so it is honest offline and never claims more than the sun tables know.
nonisolated struct DaylightWindow: Hashable, Sendable {
    enum Phase: Hashable, Sendable {
        /// Plenty of light left today.
        case day
        /// Under four hours of light left.
        case evening
        /// Dark: the picks are for the next day's light.
        case night
    }

    let phase: Phase
    /// Minutes of usable light the picks have to fit in: what is left today, or a whole
    /// day's worth at night.
    let minutesOfLight: Int
    /// "Worth a stop before dark", the board's legend.
    let headline: String
    /// "Dark in 1 h 38 min", under the legend.
    let subline: String
    /// Today's (or, at night, tomorrow's) sun, for detail screens.
    let sun: SunTimes?
    /// When the light runs out for the picks: today's dusk, or tomorrow's at night.
    let dark: Date?

    static let eveningMinutes = 240

    init(now: Date, at origin: Coordinate) {
        guard let today = Sun.times(on: now, at: origin) else {
            phase = .day
            minutesOfLight = 12 * 60
            headline = "Worth a stop today"
            subline = "Near here"
            sun = nil
            dark = nil
            return
        }
        if now < today.sunrise {
            phase = .night
            minutesOfLight = Self.minutes(today.dusk.timeIntervalSince(today.sunrise))
            headline = "Worth a stop this morning"
            subline = "Sunrise \(Format.time(today.sunrise))"
            sun = today
            dark = today.dusk
        } else if now >= today.dusk {
            let tomorrow = Sun.times(on: now.addingTimeInterval(86_400), at: origin) ?? today
            phase = .night
            minutesOfLight = Self.minutes(tomorrow.dusk.timeIntervalSince(tomorrow.sunrise))
            headline = "Worth a stop tomorrow"
            subline = "Light from \(Format.time(tomorrow.sunrise))"
            sun = tomorrow
            dark = tomorrow.dusk
        } else {
            let left = Self.minutes(today.dusk.timeIntervalSince(now))
            minutesOfLight = left
            sun = today
            dark = today.dusk
            if left > Self.eveningMinutes {
                phase = .day
                headline = "Worth a stop today"
                subline = "Light until \(Format.time(today.dusk))"
            } else {
                phase = .evening
                headline = "Worth a stop before dark"
                subline = "Dark in \(Format.span(minutes: left))"
            }
        }
    }

    private static func minutes(_ interval: TimeInterval) -> Int {
        max(0, Int((interval / 60).rounded()))
    }
}

// MARK: - Words for a place

nonisolated extension Place {
    /// The tourist-sign pictogram: the kind's symbol, finer for sights with a category.
    var discoverySymbol: String {
        guard kind == .sight, let category = sight?.category else { return kind.symbolName }
        return switch category {
        case "Museum": "building.columns.fill"
        case "Gallery": "photo.artframe"
        case "Lighthouse": "light.beacon.max.fill"
        case "Cave", "Rock arch", "Volcanic feature": "mountain.2.fill"
        case "Glowworms": "sparkles"
        case "Botanic garden": "leaf.fill"
        case "Zoo": "pawprint.fill"
        case "Aquarium": "fish.fill"
        case "Geyser": "smoke.fill"
        case "Historic site": "scroll.fill"
        default: kind.symbolName
        }
    }

    /// What it is, in a word or two, for the small line above a name: "Short walk",
    /// "Great Walk", "Waterfall", "Museum", "Hot spring".
    var discoveryLabel: String {
        if kind == .walk { return sight?.walk?.type?.displayName ?? kind.displayName }
        return sight?.category ?? kind.displayName
    }

    /// The one fact that says why it is worth the stop, or nil when the data has nothing
    /// beyond the label: "45 min return, easy", "3-4 days one way, intermediate",
    /// "20 m drop", "Free entry".
    var discoveryFact: String? {
        guard let sight else { return nil }
        if let walk = sight.walk { return walk.summary }
        if let height = sight.heightMeters { return "\(height) m drop" }
        if sight.fee == .free { return "Free entry" }
        return nil
    }

    /// Minutes a walk takes on foot, counting the way back on a one-way track, so a fit
    /// against daylight is honest. Nil for multi-day walks and walks DOC does not time.
    var walkMinutesThereAndBack: Int? {
        guard let walk = sight?.walk, walk.minDays == nil else { return nil }
        guard let minutes = walk.maxMinutes ?? walk.minMinutes else { return nil }
        return walk.route == .oneWay ? minutes * 2 : minutes
    }

    /// True for walks that need a night out or a booking: multi-day tramps and Great Walks.
    var isOvernightWalk: Bool {
        guard let walk = sight?.walk else { return false }
        return walk.minDays != nil || walk.type == .multiDay || walk.type == .greatWalk
    }

    /// Sights that are indoors behind a door, which usually shuts late in the afternoon.
    var isIndoorSight: Bool {
        guard kind == .sight, let category = sight?.category else { return false }
        return ["Museum", "Gallery", "Zoo", "Aquarium", "Theme park"].contains(category)
    }
}

// MARK: - Picks

/// One recommendation with the words that explain it.
nonisolated struct DiscoverPick: Identifiable, Hashable, Sendable {
    let hit: PlaceHit
    /// "On your Want to go list", "Saved", when it is on one of Malin's lists.
    var listNote: String?
    var id: String { hit.id }
    var place: Place { hit.place }
}

/// How the board's few picks are chosen from everything in reach.
///
/// The base order is SallyCore's `DiscoverRanking` (notability blended with distance). On
/// top of it, for the board only:
/// - a walk must fit the light that is left, counting the drive there and the walk back on
///   a one-way track; multi-day tramps and Great Walks never lead (they need a booking and
///   a pack, not a pull-over);
/// - long and hard walks give way to shorter ones, since the board answers "worth pulling
///   over for";
/// - from 5 pm museums, galleries and zoos step back, as most have shut by then
///   (Sally has no hours for them, so it does not claim they are closed, it just does not
///   lead with them);
/// - no two picks are the same thing seen twice (the Huka Falls walk, lookout and falls),
///   and a spread of kinds (two walks, one of anything else, before any kind gets a second),
///   so the board is a choice and not a list.
nonisolated enum DiscoverPicker {
    static let boardCount = 4
    static let perKindOnBoard = 2

    /// The board's picks, best first.
    static func boardPicks(
        from hits: [PlaceHit], window: DaylightWindow, now: Date, listNotes: [String: String]
    ) -> [DiscoverPick] {
        let hour = Calendar.newZealand.component(.hour, from: now)
        let scored: [(PlaceHit, Double)] = hits.compactMap { hit in
            boardScore(hit, window: window, hourOfDay: hour).map { (hit, $0) }
        }
        .sorted { $0.1 < $1.1 }
        var picks: [PlaceHit] = []
        var perKind: [PlaceKind: Int] = [:]
        // First pass: walks up to two, every other kind once, so the board is a spread.
        // Second pass: fill what is left, still at most two of a kind.
        for pass in 0..<2 {
            for (hit, _) in scored {
                if picks.count == boardCount { break }
                let kind = hit.place.kind
                let cap = pass == 0 && kind != .walk ? 1 : perKindOnBoard
                if perKind[kind, default: 0] >= cap { continue }
                if picks.contains(where: { $0.id == hit.id || isSameStop($0.place, hit.place) }) { continue }
                picks.append(hit)
                perKind[kind, default: 0] += 1
            }
        }
        picks.sort { a, b in
            let sa = scored.first { $0.0.id == a.id }?.1 ?? 0
            let sb = scored.first { $0.0.id == b.id }?.1 ?? 0
            return sa < sb
        }
        return picks.map { DiscoverPick(hit: $0, listNote: listNotes[$0.id]) }
    }

    /// Board score in metres, lower is better, or nil when it should not lead now.
    static func boardScore(_ hit: PlaceHit, window: DaylightWindow, hourOfDay: Int) -> Double? {
        let place = hit.place
        var score = DiscoverRanking.effectiveDistance(hit.distanceMeters, notability: place.notability)
        if place.kind == .walk {
            if place.isOvernightWalk { return nil }
            if let minutes = place.walkMinutesThereAndBack {
                let drive = Geo.roughDriveMinutes(distanceMeters: hit.distanceMeters)
                if minutes + drive + 15 > window.minutesOfLight { return nil }
                if minutes > 240 { score += 6_000 }
            } else {
                score += 3_000
            }
            if let hardest = place.sight?.walk?.maxDifficulty ?? place.sight?.walk?.difficulty, hardest >= .advanced {
                score += 8_000
            }
        }
        if place.isIndoorSight, window.phase != .night, hourOfDay >= 17 { return nil }
        return score
    }

    /// The best few of one kind for a section, skipping what the board already shows and
    /// repeats of the same stop. Walks that fit today's light come first.
    static func sectionPicks(
        from hits: [PlaceHit], excluding shown: Set<String>, window: DaylightWindow, count: Int, listNotes: [String: String]
    ) -> [DiscoverPick] {
        var ordered = hits.filter { !shown.contains($0.id) }
        if ordered.first?.place.kind == .walk {
            let fits = ordered.filter { fitsLight($0, window: window) }
            let rest = ordered.filter { !fitsLight($0, window: window) }
            ordered = fits + rest
        }
        var picks: [PlaceHit] = []
        for hit in ordered where !picks.contains(where: { isSameStop($0.place, hit.place) }) {
            picks.append(hit)
            if picks.count == count { break }
        }
        return picks.map { DiscoverPick(hit: $0, listNote: listNotes[$0.id]) }
    }

    /// A walk that can be done in the light left, drive included. Non-walks always fit.
    static func fitsLight(_ hit: PlaceHit, window: DaylightWindow) -> Bool {
        guard hit.place.kind == .walk else { return true }
        if hit.place.isOvernightWalk { return false }
        guard let minutes = hit.place.walkMinutesThereAndBack else { return true }
        return minutes + Geo.roughDriveMinutes(distanceMeters: hit.distanceMeters) + 15 <= window.minutesOfLight
    }

    // MARK: Same stop

    /// True when two places are one stop seen twice: within 600 m of each other, or sharing a
    /// distinctive name word ("Huka", "Pancake") within 10 km.
    static func isSameStop(_ a: Place, _ b: Place) -> Bool {
        let distance = Geo.distance(a.coordinate, b.coordinate)
        if distance < 600 { return true }
        guard distance < 10_000 else { return false }
        return !distinctiveWords(a.name).isDisjoint(with: distinctiveWords(b.name))
    }

    static func distinctiveWords(_ name: String) -> Set<String> {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = folded.split { !$0.isLetter }.map(String.init)
        return Set(words.filter { $0.count >= 4 && !commonWords.contains($0) })
    }

    private static let commonWords: Set<String> = [
        "walk", "walks", "track", "tracks", "falls", "fall", "lookout", "beach", "park", "river", "loop",
        "scenic", "reserve", "the", "and", "pools", "pool", "springs", "spring", "point", "road", "mount",
        "lake", "museum", "gallery", "garden", "gardens", "historic", "valley", "great", "circuit", "trail",
        "from", "return", "summit", "station", "house", "creek", "stream", "island", "north", "south",
        "east", "west", "upper", "lower", "via", "access", "route", "waterfall", "bush", "forest", "bridge",
        "head", "harbour", "cave", "caves", "centre", "memorial", "thermal", "base", "hill", "rocks", "bluff",
        "domain", "lagoon", "gorge", "glow", "worm", "glowworm", "glowworms", "heritage", "short", "side",
    ]
}

// MARK: - His lists

nonisolated enum DiscoverLists {
    /// Notes for places that are on Malin's lists: a saved dataset place says "Saved"; a
    /// place one of his own pins names (same name words, close by) says "On your Want to go
    /// list". Keyed by place id.
    static func notes(for hits: [PlaceHit], saved: [SavedItemHit]) -> [String: String] {
        var notes: [String: String] = [:]
        let savedIDs = Set(saved.compactMap { $0.item.place?.id })
        let pins = saved.filter { $0.item.place == nil }
        for hit in hits {
            if savedIDs.contains(hit.id) {
                notes[hit.id] = "Saved"
                continue
            }
            let words = DiscoverPicker.distinctiveWords(hit.place.name)
            guard !words.isEmpty else { continue }
            for pin in pins {
                guard let coordinate = pin.item.coordinate else { continue }
                let reach: Double = pin.item.isApproximate ? 3_500 : 1_500
                guard Geo.distance(coordinate, hit.place.coordinate) <= reach else { continue }
                let pinWords = DiscoverPicker.distinctiveWords(pin.item.name)
                if words.isSubset(of: pinWords) || pinWords.isSubset(of: words) && !pinWords.isEmpty {
                    notes[hit.id] = listNote(pin.item.listNames)
                    break
                }
            }
        }
        return notes
    }

    /// "On your Want to go list", "On your lists".
    static func listNote(_ lists: [String]) -> String {
        guard let first = lists.first else { return "On your lists" }
        return lists.count == 1 ? "On your \(first) list" : "On your \(first) list and more"
    }
}

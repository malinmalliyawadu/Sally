import Foundation
import SallyCore

/// Everything the Discover screen shows for one origin, reach and moment. Worked out off the
/// main thread from the immutable catalog; views only read it.
nonisolated struct DiscoverSnapshot: Sendable {
    struct Section: Identifiable, Sendable {
        let kind: PlaceKind
        let picks: [DiscoverPick]
        /// How many of this kind are in reach (capped at `DiscoverSnapshot.countCap`).
        let total: Int
        var id: PlaceKind { kind }
    }

    /// What the computation was asked for; the screen recomputes when this changes.
    struct Key: Hashable, Sendable {
        /// Origin rounded to about 100 m, so GPS jitter does not recompute.
        let lat: Int
        let lon: Int
        let reach: DiscoverReach
        /// Ten-minute slot of the clock, so the light moves the picks along.
        let slot: Int
        /// The saved collection's revision, so a new pin shows up.
        let savedRevision: Int

        init(origin: Coordinate, reach: DiscoverReach, now: Date, savedRevision: Int) {
            lat = Int((origin.lat * 1_000).rounded())
            lon = Int((origin.lon * 1_000).rounded())
            self.reach = reach
            slot = Int(now.timeIntervalSince1970 / 600)
            self.savedRevision = savedRevision
        }
    }

    let key: Key
    let origin: Coordinate
    /// The reach the picks came from. Wider than asked when the asked-for reach was sparse.
    let reach: DiscoverReach
    let requestedReach: DiscoverReach
    let window: DaylightWindow
    let board: [DiscoverPick]
    let sections: [Section]
    /// His own pins and saved things worth seeing in reach, nearest first.
    let lists: [SavedItemHit]

    var widened: Bool { reach != requestedReach }

    /// Section order: walks first, then the things that most often make a stop.
    static let kindOrder: [PlaceKind] = [.walk, .hotPool, .waterfall, .beach, .viewpoint, .sight, .swimming]
    static let perSection = 3
    static let countCap = 300
    /// Fewer board picks than this in reach means the reach widens by itself.
    static let sparseBoard = 3

    @concurrent
    static func make(
        key: Key, catalog: PlaceCatalog, origin: Coordinate, reach requested: DiscoverReach, now: Date, saved: [SavedItemHit]
    ) async -> DiscoverSnapshot {
        let window = DaylightWindow(now: now, at: origin)
        var reach = requested
        while true {
            let candidate = build(
                key: key, catalog: catalog, origin: origin, reach: reach, requested: requested,
                window: window, now: now, saved: saved
            )
            if candidate.board.count >= sparseBoard { return candidate }
            guard let wider = reach.wider else { return candidate }
            reach = wider
        }
    }

    private static func build(
        key: Key, catalog: PlaceCatalog, origin: Coordinate, reach: DiscoverReach, requested: DiscoverReach,
        window: DaylightWindow, now: Date, saved: [SavedItemHit]
    ) -> DiscoverSnapshot {
        let radius = reach.radiusMeters
        var byKind: [PlaceKind: [PlaceHit]] = [:]
        for kind in kindOrder {
            byKind[kind] = catalog.discover(near: origin, within: radius, kinds: [kind], limit: countCap)
        }
        let everything = kindOrder.flatMap { byKind[$0] ?? [] }
        let inReach = saved.filter { $0.distanceMeters <= radius }
        let notes = DiscoverLists.notes(for: everything, saved: inReach)
        let board = DiscoverPicker.boardPicks(from: everything, window: window, now: now, listNotes: notes)
        let shown = Set(board.map(\.id))
        let sections = kindOrder.compactMap { kind -> Section? in
            let hits = byKind[kind] ?? []
            let picks = DiscoverPicker.sectionPicks(
                from: hits, excluding: shown, window: window, count: perSection, listNotes: notes
            )
            return picks.isEmpty ? nil : Section(kind: kind, picks: picks, total: hits.count)
        }
        return DiscoverSnapshot(
            key: key, origin: origin, reach: reach, requestedReach: requested, window: window,
            board: board, sections: sections, lists: inReach
        )
    }
}

/// One kind's full list for "See all", with the walk filters.
nonisolated struct DiscoverListing: Sendable, Equatable {
    var hits: [PlaceHit] = []
    /// Before the walk filters, for "3 of 42".
    var unfilteredCount = 0

    @concurrent
    static func make(
        catalog: PlaceCatalog, kind: PlaceKind, origin: Coordinate, reach: DiscoverReach,
        length: WalkLengthFilter, grade: WalkGradeFilter
    ) async -> DiscoverListing {
        let all = catalog.discover(near: origin, within: reach.radiusMeters, kinds: [kind], limit: DiscoverSnapshot.countCap)
        let filtered = all.filter { length.includes($0.place) && grade.includes($0.place) }
        return DiscoverListing(hits: filtered, unfilteredCount: all.count)
    }
}

/// How long a walk takes, for the walk list's filter.
nonisolated enum WalkLengthFilter: String, CaseIterable, Identifiable, Sendable {
    case any
    case underHour
    case fewHours
    case dayWalk
    case overnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: "Any length"
        case .underHour: "Under 1 h"
        case .fewHours: "1 to 3 h"
        case .dayWalk: "Day walks"
        case .overnight: "Overnight"
        }
    }

    func includes(_ place: Place) -> Bool {
        guard self != .any else { return true }
        guard let walk = place.sight?.walk else { return false }
        if place.isOvernightWalk { return self == .overnight }
        guard let minutes = walk.maxMinutes ?? walk.minMinutes else { return false }
        return switch self {
        case .any: true
        case .underHour: minutes <= 60
        case .fewHours: minutes > 60 && minutes <= 180
        case .dayWalk: minutes > 180
        case .overnight: false
        }
    }
}

/// How hard a walk is, by DOC grade, for the walk list's filter.
nonisolated enum WalkGradeFilter: String, CaseIterable, Identifiable, Sendable {
    case any
    case easy
    case intermediate
    case hard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: "Any grade"
        case .easy: "Easy"
        case .intermediate: "Intermediate"
        case .hard: "Advanced"
        }
    }

    func includes(_ place: Place) -> Bool {
        guard self != .any else { return true }
        guard let walk = place.sight?.walk, let grade = walk.maxDifficulty ?? walk.difficulty else { return false }
        return switch self {
        case .any: true
        case .easy: grade <= .easy
        case .intermediate: grade == .intermediate
        case .hard: grade >= .advanced
        }
    }
}

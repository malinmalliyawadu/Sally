import Foundation
import SallyCore

/// Things to see by kind, the shared measures: the order kinds are listed in (Search's browse,
/// CarPlay's Find) and how many of a kind are counted before a list says "300+".
nonisolated enum DiscoverSnapshot {
    /// Walks first, then the things that most often make a stop.
    static let kindOrder: [PlaceKind] = [.walk, .hotPool, .waterfall, .beach, .viewpoint, .sight, .swimming]
    static let countCap = 300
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

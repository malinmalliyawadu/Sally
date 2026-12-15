import Foundation
import SallyCore

// Things worth seeing, kept free of SwiftUI: how far to look, and what to say about a place.

// MARK: - Reach

/// How far Sally looks for things to see. Straight-line radii, picked so each roughly matches its words on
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

// MARK: - Words for a place

nonisolated extension Place {
    /// The pictogram on its spot: the kind's symbol, finer for sights with a category.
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

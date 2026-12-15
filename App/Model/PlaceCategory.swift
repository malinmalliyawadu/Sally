import SallyCore

/// The eight things Sally can find: the four essentials, then the top-ups. The Search tab
/// browses them; each has one ranked list screen. Words and symbols come from SallyCore.
nonisolated enum PlaceCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case shower
    case sleep
    case food
    case diesel
    case toilet
    case showers
    case water
    case dump

    var id: String { rawValue }

    init(_ essential: Essential) {
        switch essential {
        case .shower: self = .shower
        case .sleep: self = .sleep
        case .food: self = .food
        case .diesel: self = .diesel
        }
    }

    /// The essential behind this category, nil for a top-up.
    var essential: Essential? {
        switch self {
        case .shower: .shower
        case .sleep: .sleep
        case .food: .food
        case .diesel: .diesel
        case .toilet, .showers, .water, .dump: nil
        }
    }

    /// The top-up behind this category, nil for an essential.
    var topUp: TopUp? {
        switch self {
        case .toilet: .toilet
        case .showers: .shower
        case .water: .water
        case .dump: .dumpStation
        case .shower, .sleep, .food, .diesel: nil
        }
    }

    /// "Shower", "Sleep", "Food", "Diesel", "Toilets", "Public showers", "Drinking water",
    /// "Dump stations", in SallyCore's words.
    var title: String {
        essential?.title ?? topUp!.kind.pluralName
    }

    var pictogram: String {
        essential?.symbolName ?? topUp!.kind.symbolName
    }

    /// What the empty list says.
    var emptyMessage: String {
        essential?.emptyMessage ?? "None in Sally's data near here. Plan ahead from a town."
    }
}

extension AppModel {
    /// The ranked list for a category from the current origin, best first.
    func hits(for category: PlaceCategory) -> [PlaceHit] {
        if let essential = category.essential { return answers(for: essential) }
        return nearby(category.topUp!)
    }
}

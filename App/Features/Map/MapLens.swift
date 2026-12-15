import SallyCore

/// What stands on the land: one lens at a time, chosen in the `LensBar`. The four needs, the
/// things worth seeing, his own places, then the top-ups.
nonisolated enum MapLens: String, CaseIterable, Identifiable, Hashable, Sendable {
    case sleep
    case see
    case shower
    case food
    case diesel
    case yours
    case toilet
    case showers
    case water
    case dump

    var id: String { rawValue }

    /// The lens the map opens on.
    static let opening: MapLens = .sleep

    /// The need or top-up behind this lens, as Search names it. Nil for See and Yours.
    var category: PlaceCategory? {
        switch self {
        case .sleep: .sleep
        case .shower: .shower
        case .food: .food
        case .diesel: .diesel
        case .toilet: .toilet
        case .showers: .showers
        case .water: .water
        case .dump: .dump
        case .see, .yours: nil
        }
    }

    var title: String {
        switch self {
        case .see: "See"
        case .yours: "Yours"
        default: category!.title
        }
    }

    var symbol: String {
        switch self {
        case .see: "binoculars.fill"
        case .yours: "bookmark.fill"
        default: category!.pictogram
        }
    }

    /// What the map says when nothing in this lens is in reach.
    var emptyMessage: String {
        switch self {
        case .yours: "None of your places near here. Import your Google Maps lists from Search."
        case .see: "Nothing worth pulling over for in Sally's data near here."
        default: category!.emptyMessage
        }
    }

    var item: LensItem { LensItem(id: rawValue, title: title, symbol: symbol) }
}

import Foundation
import SallyCore

/// How a category list is ordered.
nonisolated enum ListOrder: String, Hashable, Sendable {
    /// Sally's ranking: free camps first, discount diesel brands first (see `CampRanking`
    /// and `DieselRanking`). For other categories this is the same as nearest.
    case sally
    /// Strictly by straight-line distance.
    case nearest
}

/// A filter chip on a category list.
nonisolated enum ListFilter: String, Hashable, Sendable, Identifiable {
    case all
    case free
    case doc
    case holidayParks
    case nzmca
    case discount
    case openNow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .free: "Free"
        case .doc: "DOC"
        case .holidayParks: "Holiday parks"
        case .nzmca: "NZMCA"
        case .discount: "Discount brands"
        case .openNow: "Open now"
        }
    }

    var symbol: String? {
        switch self {
        case .all: nil
        case .free: "checkmark.circle"
        case .doc: "leaf"
        case .holidayParks: "house"
        case .nzmca: "car"
        case .discount: "tag"
        case .openNow: "clock"
        }
    }

    /// Whether a place passes. `now` only matters for `openNow`.
    func includes(_ place: Place, now: Date) -> Bool {
        switch self {
        case .all: true
        case .free: place.camp?.fee == .free
        case .doc: place.camp?.type == .doc
        case .holidayParks: place.camp?.type == .holidayPark
        case .nzmca: place.camp?.type == .nzmca
        case .discount: place.fuel?.tier == .discount
        case .openNow: place.usableStatus(at: now).isOpen == true
        }
    }
}

nonisolated extension PlaceCategory {
    /// The chips this list offers. Empty when filtering would not help.
    var filters: [ListFilter] {
        switch self {
        case .sleep: [.all, .free, .doc, .holidayParks, .nzmca]
        case .diesel: [.all, .discount, .openNow]
        case .food, .toilet: [.all, .openNow]
        case .shower, .showers, .water, .dump: []
        }
    }

    /// True when Sally's order differs from nearest for this profile, so the list offers a
    /// choice.
    func offersOrderChoice(profile: TravelProfile) -> Bool {
        switch self {
        case .sleep: profile.preferFreeCamps
        case .diesel: true
        default: false
        }
    }

    /// The order in plain words, for the list header.
    func orderDescription(_ order: ListOrder, profile: TravelProfile) -> String {
        if self == .food { return "Full supermarkets first, then nearest" }
        guard order == .sally, offersOrderChoice(profile: profile) else {
            return self == .sleep ? "Campgrounds first, then nearest" : "Nearest first"
        }
        return self == .sleep ? "Free first, then nearest" : "Discount brands first, then nearest"
    }

    /// The place kinds listed.
    var kinds: Set<PlaceKind> {
        if let essential { return [essential.primaryKind] }
        return [topUp!.kind]
    }
}

/// One category list worked out for a moment and place. Ranking runs off the main thread on
/// the immutable catalog.
nonisolated enum CategoryListing {
    static let limit = 40

    @concurrent
    static func rank(
        catalog: PlaceCatalog, category: PlaceCategory, filter: ListFilter, order: ListOrder,
        profile: TravelProfile, origin: Coordinate, now: Date
    ) async -> [PlaceHit] {
        let sally = order == .sally && category.offersOrderChoice(profile: profile)
        return catalog.ranked(category.kinds, from: origin, limit: limit) { place, distance in
            guard canList(place, category: category, filter: filter, profile: profile) else { return nil }
            guard filter.includes(place, now: now) else { return nil }
            return rankingDistance(place, distance: distance, category: category, sallyOrder: sally)
        }
    }

    /// The distance a place is ordered by, the same rules as the answers on Today and in Search:
    /// - Sleep: free camps first in Sally's order; nearest first otherwise, with places that
    ///   are not campgrounds (a paid car park, a motel) still behind proper camps.
    /// - Diesel: discount brands first in Sally's order.
    /// - Food: always full-range supermarkets first unless a smaller shop is much closer.
    /// - Everything else: nearest first.
    static func rankingDistance(_ place: Place, distance: Double, category: PlaceCategory, sallyOrder: Bool) -> Double {
        switch category {
        case .sleep:
            sallyOrder ? CampRanking.effectiveDistance(distance, camp: place.camp)
                : CampRanking.nearestDistance(distance, camp: place.camp)
        case .diesel:
            sallyOrder ? DieselRanking.effectiveDistance(distance, tier: place.fuel?.tier) : distance
        case .food:
            FoodRanking.effectiveDistance(distance, supermarket: place.supermarket)
        default:
            distance
        }
    }

    /// Essentials list only what Malin can use (his gyms, camps his van and memberships
    /// allow, stations not known to lack diesel). Top-ups list everything.
    private static func canList(_ place: Place, category: PlaceCategory, filter: ListFilter, profile: TravelProfile) -> Bool {
        guard category.essential != nil else { return true }
        return profile.canUse(place)
    }
}

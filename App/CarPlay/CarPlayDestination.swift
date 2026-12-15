import Foundation
import SallyCore

/// Somewhere CarPlay can send Malin: a place from the dataset or one of his saved things,
/// with its distance when it was listed.
nonisolated enum CarPlayDestination: Hashable, Sendable {
    case place(Place, distanceMeters: Double)
    case saved(SavedItem, distanceMeters: Double)

    var name: String {
        switch self {
        case .place(let place, _): place.name
        case .saved(let item, _): item.name
        }
    }

    var coordinate: Coordinate? {
        switch self {
        case .place(let place, _): place.coordinate
        case .saved(let item, _): item.coordinate
        }
    }

    /// True for a pin whose position is only approximate: directions then search for its
    /// name near that point instead of driving to the point itself.
    var isApproximate: Bool {
        if case .saved(let item, _) = self { return item.isApproximate }
        return false
    }

    /// False only for a pin with nowhere to go: no exact position, no name, no link.
    var canGo: Bool {
        switch self {
        case .place: true
        case .saved(let item, _): Directions.isAvailable(for: item)
        }
    }

    /// The dataset place behind this destination, if there is one.
    var place: Place? {
        switch self {
        case .place(let place, _): place
        case .saved(let item, _): item.place
        }
    }

    /// Stable identity, for finding the destination again after the van moves.
    var id: String {
        switch self {
        case .place(let place, _): "place:\(place.id)"
        case .saved(let item, _): item.id
        }
    }

    /// The way to this destination in `app`, opened from the CarPlay scene by
    /// `Directions.open(_:from:in:)` so the maps app comes up on the car's screen.
    ///
    /// The phone's rule (`Directions`): an exact position goes straight to driving
    /// directions; an approximate pin searches for its name around the point. The car's
    /// screen only opens navigation apps, so a pin's Google Maps web link is never used here.
    func route(in app: MapsApp) -> Directions.Route? {
        switch self {
        case .place(let place, _): Directions.route(to: place.coordinate, named: place.name, in: app)
        case .saved(let item, _): Directions.route(for: item, in: app, allowsWebLink: false)
        }
    }
}

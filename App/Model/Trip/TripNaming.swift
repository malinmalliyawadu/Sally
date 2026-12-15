import Foundation
import SallyCore

/// Names a stay from where the van stood: the camp it was at, else one of Malin's own pins,
/// else the nearest town ("Near Twizel"). Needs the dataset, so it runs in the foreground.
nonisolated struct TripNaming: Sendable {
    /// A camp this close is where he stayed. Tight, because camps cluster in towns.
    static let campMeters: Double = 200
    /// One of his own pins this close names the stay ("Sam's place").
    static let pinMeters: Double = 150

    struct Pin: Sendable {
        let coordinate: Coordinate
        let name: String
    }

    let catalog: PlaceCatalog
    let gazetteer: TownGazetteer
    let pins: [Pin]

    /// Only pins whose position is exact can name a stay; approximate ones may be kilometres out.
    init(catalog: PlaceCatalog, gazetteer: TownGazetteer, pins: [Pin]) {
        self.catalog = catalog
        self.gazetteer = gazetteer
        self.pins = pins
    }

    /// The place a stay is at, if it is a camp in the dataset, and its name.
    func match(_ coordinate: Coordinate) -> (placeID: String?, name: String?) {
        if let camp = catalog.nearest([.camp], to: coordinate, limit: 1, within: Self.campMeters).first {
            return (camp.place.id, camp.place.name)
        }
        let nearestPin = pins
            .map { ($0, Geo.distance($0.coordinate, coordinate)) }
            .filter { $0.1 <= Self.pinMeters }
            .min { $0.1 < $1.1 }
        if let pin = nearestPin?.0 { return (nil, pin.name) }
        if let town = gazetteer.nearest(to: coordinate) { return (nil, "Near \(town.town.name)") }
        return (nil, nil)
    }

    /// The places worth seeing that a stop counts as a visit to: within a few hundred metres,
    /// further for long things (a walk's track starts away from its point, a beach is long).
    func visitedPlaces(near coordinate: Coordinate) -> [String] {
        catalog.nearest(PlaceKind.discoveryKinds, to: coordinate, limit: 6, within: 500)
            .filter { $0.distanceMeters <= Self.visitMeters($0.place.kind) }
            .map(\.place.id)
    }

    static func visitMeters(_ kind: PlaceKind) -> Double {
        switch kind {
        case .walk, .beach: 500
        case .viewpoint, .waterfall, .hotPool, .swimming, .sight: 250
        default: 0
        }
    }
}

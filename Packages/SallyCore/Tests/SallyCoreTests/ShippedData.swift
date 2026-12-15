import Foundation
@testable import SallyCore

/// The dataset the app ships, read from App/Resources in this checkout, loaded once.
enum ShippedData {
    static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "App/Resources")

    static let catalog: PlaceCatalog = {
        let urls = ["places.json", "discover.json"].map { resources.appending(path: $0) }
        guard let catalog = try? PlaceCatalog.load(from: urls) else {
            preconditionFailure("App/Resources/places.json and discover.json must be present")
        }
        return catalog
    }()

    static let towns: TownGazetteer = {
        guard let towns = try? TownGazetteer.load(from: resources.appending(path: "towns.json")) else {
            preconditionFailure("App/Resources/towns.json must be present")
        }
        return towns
    }()
}

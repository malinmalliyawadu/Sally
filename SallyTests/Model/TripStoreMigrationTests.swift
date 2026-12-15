import Foundation
import SallyCore
import SwiftData
import Testing
@testable import Sally

/// Malin's phone has a real store with hundreds of imported pins, made before the trip log
/// existed. Opening it with the trip models added must keep every record.
struct TripStoreMigrationTests {
    /// The schema the app shipped before the trip log.
    static let schemaBeforeTrip = Schema([SavedPlace.self, SavedPin.self, DieselPriceLog.self, FillUp.self])

    @Test func `A store made before the trip log opens with everything in it`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sally-migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "default.store")

        do {
            let container = try ModelContainer(
                for: Self.schemaBeforeTrip, configurations: ModelConfiguration(schema: Self.schemaBeforeTrip, url: url)
            )
            let context = ModelContext(container)
            for index in 0..<400 {
                let pin = SavedPin(
                    key: "test:\(index)", name: "Pin \(index)",
                    coordinate: Coordinate(lat: -41 + Double(index) / 1000, lon: 174), listNames: ["Want to go"],
                    source: .googleSavedList, accuracy: index.isMultiple(of: 3) ? .approximate : .exact
                )
                pin.tags = ["tag"]
                context.insert(pin)
            }
            context.insert(SavedPlace(placeID: "osm:node/1", note: "Level and quiet"))
            context.insert(DieselPriceLog(placeID: "osm:node/2", centsPerLitre: 189.9))
            context.insert(FillUp(litres: 52, totalCost: 98.5))
            try context.save()
        }

        let store = UserStore(url: url)
        #expect(store.container.configurations.allSatisfy { !$0.isStoredInMemoryOnly })
        #expect(store.pins().count == 400)
        #expect(store.pin(key: "test:3")?.accuracy == .approximate)
        #expect(store.pin(key: "test:7")?.listNames == ["Want to go"])
        #expect(store.savedPlace("osm:node/1")?.note == "Level and quiet")
        #expect(store.latestDieselPrice(at: "osm:node/2")?.centsPerLitre == 189.9)
        #expect(store.fillUps().count == 1)

        // The new tables work in the migrated store and survive reopening it.
        let archive = TripArchive(container: store.container, seedMode: false)
        archive.record(
            TripVisitReport(coordinate: Coordinate(lat: -38.6857, lon: 176.0702), accuracy: 40, arrival: .now.addingTimeInterval(-3600), departure: nil),
            receivedAt: .now
        )
        #expect(archive.visits().count == 1)

        let reopened = UserStore(url: url)
        #expect(reopened.pins().count == 400)
        #expect(TripArchive(container: reopened.container, seedMode: false).visits().count == 1)
    }
}

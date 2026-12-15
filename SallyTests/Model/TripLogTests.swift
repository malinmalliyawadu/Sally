import Foundation
import SallyCore
import SwiftData
import Testing
@testable import Sally

/// The trip log over a real (in-memory) SwiftData store: visits in, stays out, and his edits
/// kept through every recompute.
struct TripLogTests {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    static let camp = Coordinate(lat: -38.6857, lon: 176.0702)
    static let napier = Coordinate(lat: -39.4928, lon: 176.9120)
    static let falls = Coordinate(lat: -38.6480, lon: 176.0890)

    static func nz(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.newZealand.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    let clock = Clock(Self.nz(2026, 12, 20, 12))
    let archive = TripArchive(container: UserStore(inMemory: true).container, seedMode: false)
    let log: TripLog

    init() {
        let clock = clock
        log = TripLog(archive: archive, recorder: nil, now: { clock.now })
    }

    /// One night at `at`, arriving at 5 pm on `day` and leaving at 9 am.
    func night(_ day: Int, at: Coordinate = Self.camp) {
        log.ingest(TripVisitReport(coordinate: at, accuracy: 40, arrival: Self.nz(2026, 12, day, 17), departure: Self.nz(2026, 12, day + 1, 9)))
    }

    var naming: TripNaming {
        let campPlace = Place(
            id: "doc:camp", kind: .camp, name: "Five Mile Bay", lat: Self.camp.lat, lon: Self.camp.lon,
            camp: CampInfo(type: .freedom, fee: .free), source: .doc
        )
        let fallsPlace = Place(id: "osm:falls", kind: .waterfall, name: "Huka Falls", lat: Self.falls.lat, lon: Self.falls.lon, source: .osm)
        let town = Town(id: "napier", name: "Napier", lat: Self.napier.lat + 0.01, lon: Self.napier.lon, rank: "city")
        return TripNaming(catalog: PlaceCatalog(places: [campPlace, fallsPlace]), gazetteer: TownGazetteer(towns: [town]), pins: [])
    }

    @Test func `A visit reported on arrival and again on departure is stored once`() {
        let arrival = Self.nz(2026, 12, 14, 17)
        log.ingest(TripVisitReport(coordinate: Self.camp, accuracy: 60, arrival: arrival, departure: nil))
        log.ingest(TripVisitReport(coordinate: Self.camp, accuracy: 40, arrival: arrival.addingTimeInterval(5), departure: Self.nz(2026, 12, 15, 9)))
        #expect(archive.visits().count == 1)
        #expect(archive.visits().first?.departure == Self.nz(2026, 12, 15, 9))
        #expect(log.nightCount == 1)
        #expect(log.stays.first?.nightsLabel == "Night 1")
    }

    @Test func `Stays read newest first with night numbers, the trail and the distance`() {
        night(14)
        night(15)
        night(16, at: Self.napier)
        #expect(log.stays.map(\.nightsLabel) == ["Night 3", "Nights 1 to 2"])
        #expect(log.nightCount == 3)
        #expect(log.trail == [Self.camp, Self.napier])
        #expect(log.distanceText == TripLog.atLeastText(Geo.distance(Self.camp, Self.napier)))
        #expect(log.distanceText?.hasPrefix("at least ") == true)
        #expect(log.stays.last?.arrival == Self.nz(2026, 12, 14, 17))
    }

    @Test func `Tonight shows while he is parked for the evening`() {
        clock.now = Self.nz(2026, 12, 20, 21)
        log.ingest(TripVisitReport(coordinate: Self.camp, accuracy: 40, arrival: Self.nz(2026, 12, 20, 18), departure: nil))
        #expect(log.tonight?.firstNight == TripDay(year: 2026, month: 12, day: 20))
        #expect(log.nightCount == 1)
    }

    @Test func `His name and note survive the stay growing`() throws {
        night(14)
        let id = try #require(log.stays.first?.id)
        log.rename(id, to: "  Lake front  ")
        log.setNote("Ducks at dawn", for: id)
        night(15)
        #expect(log.stays.count == 1)
        #expect(log.stays.first?.id == id)
        #expect(log.stays.first?.nights == 2)
        #expect(log.stays.first?.name == "Lake front")
        #expect(log.stays.first?.isNamedByUser == true)
        #expect(log.stays.first?.note == "Ducks at dawn")
        log.rename(id, to: " ")
        #expect(log.stays.first?.isNamedByUser == false)
    }

    @Test func `A deleted stay does not come back when more visits arrive, until he restores it`() throws {
        night(14)
        let id = try #require(log.stays.first?.id)
        log.delete(id)
        #expect(log.stays.isEmpty)
        night(15)
        log.recompute()
        #expect(log.stays.isEmpty)
        #expect(log.nightCount == 0)
        log.restore(id)
        #expect(log.stays.map(\.nights) == [2])
    }

    @Test func `A hidden stay is not counted and can be brought back`() throws {
        night(14)
        night(16, at: Self.napier)
        let id = try #require(log.stays.last?.id)
        log.setHidden(true, for: id)
        #expect(log.nightCount == 1)
        #expect(log.hiddenStays.map(\.id) == [id])
        // Hidden nights are known, so the night after does not show a gap for them.
        #expect(log.stays.first?.unrecordedNightsBefore == 0)
        log.setHidden(false, for: id)
        #expect(log.nightCount == 2)
        #expect(log.stays.first?.unrecordedNightsBefore == 1)
    }

    @Test func `A stay added by hand counts and wins over what Sally noted on those nights`() {
        night(14)
        let id = log.addStay(firstNight: TripDay(year: 2026, month: 12, day: 14), nights: 1, coordinate: Self.napier, name: "Sam's place")
        #expect(log.stays.map(\.id) == [id])
        #expect(log.stays.first?.name == "Sam's place")
        #expect(log.nightCount == 1)
        log.delete(id)
        #expect(log.stays.count == 1)
        #expect(log.stays.first?.id != id)
    }

    @Test func `Stays are named by camp, else town, and fixing the place sticks`() throws {
        log.namingOverride = naming
        night(14)
        night(16, at: Self.napier)
        #expect(log.stays.map(\.name) == ["Near Napier", "Five Mile Bay"])
        #expect(log.stays.last?.placeID == "doc:camp")
        let napierStay = try #require(log.stays.first?.id)
        log.setPlace("doc:camp", for: napierStay)
        #expect(log.stays.first?.placeIsUserSet == true)
        #expect(log.stays.first?.coordinate == Self.camp)
        log.recompute()
        #expect(log.stays.first?.name == "Five Mile Bay")
        #expect(log.stays.first?.coordinate == Self.camp)
        log.setPlace(nil, for: napierStay)
        #expect(log.stays.first?.coordinate == Self.napier)
        #expect(log.stays.first?.name == "Near Napier")
    }

    @Test func `A stop of 20 minutes at a waterfall counts as having been there`() {
        log.namingOverride = naming
        log.ingest(TripVisitReport(coordinate: Self.falls, accuracy: 30, arrival: Self.nz(2026, 12, 15, 11), departure: Self.nz(2026, 12, 15, 11, 25)))
        #expect(log.visitedPlaceIDs.contains("osm:falls"))
        #expect(log.stays.isEmpty)
    }

    @Test func `A quick stop does not count as a visit`() {
        log.namingOverride = naming
        log.ingest(TripVisitReport(coordinate: Self.falls, accuracy: 30, arrival: Self.nz(2026, 12, 15, 11), departure: Self.nz(2026, 12, 15, 11, 10)))
        #expect(!log.visitedPlaceIDs.contains("osm:falls"))
    }

    @Test func `Erasing the trip clears every visit and stay`() {
        night(14)
        log.eraseTrip()
        #expect(archive.visits().isEmpty)
        #expect(log.stays.isEmpty)
        #expect(log.nightCount == 0)
        #expect(log.distanceText == nil)
    }

    @Test func `Turning recording off ends the open visit then`() {
        log.ingest(TripVisitReport(coordinate: Self.camp, accuracy: 40, arrival: Self.nz(2026, 12, 14, 17), departure: nil))
        log.recordingStopped(at: Self.nz(2026, 12, 15, 10))
        clock.now = Self.nz(2026, 12, 20, 12)
        log.recompute()
        #expect(log.nightCount == 1)
        #expect(archive.visits().first?.departure == Self.nz(2026, 12, 15, 10))
    }

    #if DEBUG
    @Test func `The seeded trip is 14 stays, kept apart from real ones and cleared without touching them`() {
        let container = UserStore(inMemory: true).container
        let shared = TripArchive(container: container, seedMode: false)
        let clock = clock
        shared.record(TripVisitReport(coordinate: Self.camp, accuracy: 40, arrival: Self.nz(2026, 12, 1, 17), departure: Self.nz(2026, 12, 2, 9)), receivedAt: clock.now)
        TripSeed.write(into: shared, catalog: .empty, now: clock.now)
        let seeded = TripLog(archive: shared, recorder: nil, now: { clock.now })
        #expect(seeded.stays.count == 14)
        #expect(seeded.nightCount == 19)
        #expect(seeded.stays.filter { $0.unrecordedNightsBefore > 0 }.map(\.unrecordedNightsBefore) == [1])
        #expect(seeded.stays.last?.coordinate.lat ?? 0 > -34.5)
        #expect(seeded.stays.first?.coordinate.lat ?? 0 < -45)
        #expect(seeded.distanceText != nil)

        // Writing it again gives the same trip.
        TripSeed.write(into: shared, catalog: .empty, now: clock.now)
        seeded.recompute()
        #expect(seeded.stays.count == 14)

        shared.eraseSeed()
        seeded.recompute()
        #expect(seeded.stays.count == 1)
        #expect(shared.visits().count == 1)
    }
    #endif
}

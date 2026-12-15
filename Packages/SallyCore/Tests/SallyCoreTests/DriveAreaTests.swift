import Foundation
import Testing
@testable import SallyCore

/// Harbours, sounds and ranges a straight line crosses. Real drive times are from knowledge
/// of the roads, rounded, except the Wellington ones the brief measured in Maps (Pūtangirua
/// Pinnacles 2 h 05) or gave (Corner Creek about 2 h, Masterton about 1 h 40).
@Suite("Drive areas")
struct DriveAreaTests {
    static let nairnStreet = Coordinate(lat: -41.2993, lon: 174.7700)

    /// One pair per area: from, to, the area the far end is in, and the real drive in minutes.
    static let pairs: [(String, Coordinate, Coordinate, DriveArea, Int)] = [
        ("Wellington to Catchpool", nairnStreet, Coordinate(lat: -41.352, lon: 174.9231), .wellingtonEast, 45),
        ("Wellington to Baring Head", nairnStreet, Coordinate(lat: -41.4081, lon: 174.8711), .wellingtonEast, 45),
        ("Wellington to Corner Creek", nairnStreet, Coordinate(lat: -41.3736, lon: 175.0388), .southWairarapa, 120),
        ("Wellington to the Pinnacles", nairnStreet, Coordinate(lat: -41.4468, lon: 175.2466), .southWairarapa, 125),
        ("Port Chalmers to Taiaroa Head", Coordinate(lat: -45.816, lon: 170.62), Coordinate(lat: -45.775, lon: 170.73), .otagoPeninsula, 55),
        ("Lyttelton to Diamond Harbour", Coordinate(lat: -43.603, lon: 172.72), Coordinate(lat: -43.628, lon: 172.73), .lytteltonSouth, 35),
        ("Picton to Portage", Coordinate(lat: -41.29, lon: 174.0), Coordinate(lat: -41.20, lon: 174.03), .marlboroughSounds, 65),
        ("Nelson to French Pass", Coordinate(lat: -41.27, lon: 173.28), Coordinate(lat: -40.93, lon: 173.84), .frenchPass, 150),
        ("Nelson to Tākaka", Coordinate(lat: -41.27, lon: 173.28), Coordinate(lat: -40.856, lon: 172.807), .goldenBay, 110),
        ("Auckland to Devonport", Coordinate(lat: -36.8485, lon: 174.7633), Coordinate(lat: -36.83, lon: 174.795), .devonport, 20),
        ("Auckland to Āwhitu", Coordinate(lat: -36.8485, lon: 174.7633), Coordinate(lat: -37.10, lon: 174.62), .awhitu, 80),
        ("Helensville to Pouto", Coordinate(lat: -36.68, lon: 174.45), Coordinate(lat: -36.37, lon: 174.15), .pouto, 165),
        ("Ruakākā to Ocean Beach", Coordinate(lat: -35.90, lon: 174.45), Coordinate(lat: -35.837, lon: 174.575), .whangareiHeads, 50),
        ("Taupō to Waihāhā", Coordinate(lat: -38.6857, lon: 176.0702), Coordinate(lat: -38.72, lon: 175.68), .taupoWest, 70),
    ]

    @Test func `every added area has its pair, within 20 percent of the drive`() throws {
        for (name, from, to, area, real) in Self.pairs {
            #expect(DriveArea.of(to) == area, "\(name)")
            #expect(!Landmass.sameDriveArea(from, to), "\(name)")
            let estimate = try #require(Landmass.drivingMinutes(from: from, to: to), "\(name)")
            #expect(abs(Double(estimate) / Double(real) - 1) <= 0.2, "\(name): \(estimate) min against \(real)")
            #expect(Landmass.drivingMinutes(from: to, to: from) == estimate, "\(name) both ways")
            // The road is much longer than the line: that is why the area is there.
            let legs = try #require(Landmass.drivingLegsMeters(from: from, to: to))
            #expect(legs >= Geo.distance(from, to), "\(name)")
        }
    }

    @Test func `Wellington's harbour and the Remutaka range are driven round`() throws {
        let corner = Coordinate(lat: -41.3736, lon: 175.0388)
        // Straight it is 23 km; by road it is the Remutaka summit and Featherston.
        #expect(Geo.distance(Self.nairnStreet, corner) < 25_000)
        #expect(try #require(Landmass.drivingLegsMeters(from: Self.nairnStreet, to: corner)) > 70_000)
        let baring = Coordinate(lat: -41.4081, lon: 174.8711)
        #expect(try #require(Landmass.drivingMinutes(from: Self.nairnStreet, to: baring)) >= 35)
        // The city's own side stays as it was.
        let ngatitoa = Coordinate(lat: -41.0983, lon: 174.8651)
        #expect(Landmass.sameDriveArea(Self.nairnStreet, ngatitoa))
        #expect(Landmass.sameDriveArea(Self.nairnStreet, Coordinate(lat: -41.12, lon: 175.07)))  // Upper Hutt
        // Masterton and Featherston are over the hill by the highway: the straight line is fair.
        #expect(Landmass.sameDriveArea(Self.nairnStreet, Coordinate(lat: -40.9511, lon: 175.6575)))
        // Eastbourne and Wainuiomata are one side; Turakirae Head is theirs, not the Wairarapa's.
        #expect(DriveArea.of(Coordinate(lat: -41.29, lon: 174.897)) == .wellingtonEast)
        #expect(DriveArea.of(Coordinate(lat: -41.2608, lon: 174.9446)) == .wellingtonEast)
        #expect(DriveArea.of(Coordinate(lat: -41.43, lon: 174.92)) == .wellingtonEast)
        #expect(DriveArea.of(Coordinate(lat: -41.3588, lon: 174.85)) == .wellingtonEast)  // Old Pencarrow
        #expect(DriveArea.of(Coordinate(lat: -41.32, lon: 174.83)) == .open(.northIsland))  // Seatoun
        #expect(DriveArea.of(Coordinate(lat: -41.3899, lon: 175.1453)) == .southWairarapa)  // Lake Ferry
    }

    @Test func `camps over the water rank by the road`() throws {
        let catalog = ShippedData.catalog
        let order = catalog.answers(for: .sleep, near: Self.nairnStreet, profile: TravelProfile(), limit: 10).map(\.place.name)
        let ngatitoa = try #require(order.firstIndex(of: "Ngatitoa Domain Camping"))
        if let catchpool = order.firstIndex(of: "Catchpool Camp Ground") { #expect(ngatitoa < catchpool) }
        if let corner = order.firstIndex(of: "Corner Creek Campsite") { #expect(ngatitoa < corner) }
    }

    @Test func `ideas over the water say how long the road is`() {
        let catalog = ShippedData.catalog
        let checks: [(String, Int)] = [("Pūtangirua Pinnacles", 95), ("Baring Head Lighthouse", 35), ("Old Pencarrow Lighthouse", 30)]
        var seen: Set<String> = []
        for d in 0..<14 {
            let ideas = DayIdeas.ideas(
                from: .init(catalog: catalog, origin: Self.nairnStreet, now: nz(2026, 12, 15 + d, 9), towns: ShippedData.towns), limit: 6
            )
            for idea in ideas {
                for (name, least) in checks where idea.hero.name == name {
                    seen.insert(name)
                    #expect((idea.driveMinutes ?? 0) >= least, "\(name): \(idea.driveText)")
                }
                // Every step is on the hero's own side of the water.
                for step in idea.steps where step.distanceFromHeroMeters > 0 {
                    #expect(Landmass.sameDriveArea(step.coordinate, idea.hero.coordinate), "\(idea.hero.name): \(step.name)")
                }
            }
        }
        #expect(!seen.isEmpty)
    }
}

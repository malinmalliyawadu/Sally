#if DEBUG
import Foundation
import SallyCore

/// `-sallySeedTrip`: an invented trip from Cape Reinga to Queenstown, 14 stays at real camps
/// from the dataset, with a night missing after Napier, a daytime stop at something worth
/// seeing on most travel days, and the last stay at Queenstown still going (tonight is in
/// progress after 6 pm). Written as visits marked `isSeed`, so it goes through the same
/// rules as real ones and never mixes with them; `-sallyClearTrip` removes it. Writing it
/// again replaces it, so it is idempotent. DEBUG only.
enum TripSeed {
    struct Waypoint {
        let lat: Double
        let lon: Double
        /// Nil for the last stay: still there.
        let nights: Int?
        /// Nights with no data after this stay.
        var gapAfter = 0
    }

    static let route: [Waypoint] = [
        Waypoint(lat: -34.4296, lon: 172.6800, nights: 1),  // Cape Reinga
        Waypoint(lat: -35.1700, lon: 173.1530, nights: 1),  // Ahipara
        Waypoint(lat: -35.2820, lon: 174.0910, nights: 2),  // Paihia
        Waypoint(lat: -36.8400, lon: 175.8000, nights: 2),  // Hahei
        Waypoint(lat: -38.1370, lon: 176.2510, nights: 1),  // Rotorua
        Waypoint(lat: -38.6860, lon: 176.0700, nights: 2),  // Taupō
        Waypoint(lat: -39.4930, lon: 176.9120, nights: 1, gapAfter: 1),  // Napier
        Waypoint(lat: -41.2900, lon: 174.7800, nights: 1),  // Wellington
        Waypoint(lat: -41.2900, lon: 174.0000, nights: 1),  // Picton
        Waypoint(lat: -41.8030, lon: 172.8450, nights: 1),  // St Arnaud
        Waypoint(lat: -42.1080, lon: 171.3360, nights: 2),  // Punakaiki
        Waypoint(lat: -43.3880, lon: 170.1830, nights: 1),  // Franz Josef
        Waypoint(lat: -44.7000, lon: 169.1300, nights: 2),  // Wānaka
        Waypoint(lat: -45.0310, lon: 168.6630, nights: nil),  // Queenstown
    ]

    /// The route, or a longer trip of `count` stays for testing the wall at scale
    /// (`-sallySeedTripStays`): the same route driven again and again, each lap a little off
    /// the last, every stay snapped to a real camp.
    static func waypoints(count: Int?) -> [Waypoint] {
        guard let count, count > route.count else { return route }
        let legs = route.count - 1
        var out: [Waypoint] = []
        for index in 0..<(count - 1) {
            let base = route[index % legs]
            let lap = Double(index / legs)
            out.append(Waypoint(lat: base.lat + sin(lap * 1.3) * 0.2, lon: base.lon + cos(lap * 0.9) * 0.2,
                                nights: base.nights, gapAfter: base.gapAfter))
        }
        out.append(route[legs])
        return out
    }

    static func write(into archive: TripArchive, catalog: PlaceCatalog, now: Date) {
        let route = waypoints(count: LaunchOptions.current.seedTripStays)
        archive.eraseSeed()
        archive.enterSeedMode()
        let rules = archive.rules
        let calendar = rules.calendar

        // The last stay began yesterday evening; walk back from there.
        var firstDays: [TripDay] = Array(repeating: TripDay(index: 0), count: route.count)
        var day = rules.night(containing: now).adding(-1)
        for index in route.indices.reversed() {
            if index < route.count - 1 {
                day = day.adding(-(route[index].nights ?? 1) - route[index].gapAfter)
            }
            firstDays[index] = day
        }

        for (index, waypoint) in route.enumerated() {
            let target = Coordinate(lat: waypoint.lat, lon: waypoint.lon)
            let camp = catalog.nearest([.camp], to: target, limit: 1, within: 30_000).first?.place.coordinate ?? target
            let first = firstDays[index]
            // Between 3 pm and half past ten, so the posters span the evening's light.
            let minutes = 15 * 60 + (index * 97) % (7 * 60 + 30)
            let arrival = first.date(hour: minutes / 60, minute: minutes % 60, calendar: calendar)
            let departure = waypoint.nights.map { first.adding($0).date(hour: 9, minute: 30, calendar: calendar) }
            // A few metres off the camp's point, as a real fix would be.
            let parked = Coordinate(lat: camp.lat + 0.0002, lon: camp.lon - 0.0002)
            archive.record(
                TripVisitReport(coordinate: parked, accuracy: 35, arrival: arrival, departure: departure),
                receivedAt: departure ?? arrival, isSeed: true
            )
            // A stop at something worth seeing on the way in.
            if index > 0, let sight = catalog.nearest(PlaceKind.discoveryKinds, to: camp, limit: 1, within: 25_000).first {
                let start = first.date(hour: 13, calendar: calendar)
                let end = start.addingTimeInterval(45 * 60)
                archive.record(
                    TripVisitReport(coordinate: sight.place.coordinate, accuracy: 40, arrival: start, departure: end),
                    receivedAt: end, isSeed: true
                )
            }
        }
    }
}
#endif

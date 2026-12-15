import Foundation
import Testing
@testable import SallyCore

@Test func placeRoundTripsThroughJSON() throws {
    let place = Place(
        id: "snap:2534", kind: .gym, name: "Snap Fitness Timaru", brand: "Snap Fitness",
        lat: -44.38215423, lon: 171.2382462, address: "99 Evans St", locality: "Timaru",
        hours: "24/7", facilities: [.showers, .toilets],
        gym: GymInfo(chain: .snap, access24h: true), source: .snap
    )
    let data = try JSONEncoder().encode(place)
    #expect(try JSONDecoder().decode(Place.self, from: data) == place)
}

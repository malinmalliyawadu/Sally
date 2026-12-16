import Foundation
import SallyCore
import Testing
@testable import Sally

/// The van's power on the car's screen: Today's row and the Power screen it opens.
@MainActor
struct CarPlayPowerTests {
    // 2 pm on a Tuesday in Taupō (NZDT, UTC+13).
    let now = ISO8601DateFormatter().date(from: "2026-12-15T01:00:00Z")!
    let origin = Coordinate(lat: -38.6857, lon: 176.0702)
    let limits = CarPlayLimits(maxItems: 24, maxSections: 6)

    let gym = Place(
        id: "snap:1", kind: .gym, name: "Snap Fitness Taupō", brand: "Snap Fitness", lat: -38.69, lon: 176.07,
        hours: "24/7", gym: GymInfo(chain: .snap, access24h: true), source: .snap
    )
    let park = Place(
        id: "osm:park", kind: .camp, name: "Taupō Holiday Park", lat: -38.70, lon: 176.08, facilities: [.power],
        camp: CampInfo(type: .holidayPark, fee: .paid, selfContainedOnly: false), source: .osm
    )

    func outlook(state: ChargerState, volts: Double, amps: Double = 0, watts: Int?, river: Int?) -> PowerOutlook {
        PowerOutlook(
            charger: SolarChargerRecord(state: state, batteryVolts: volts, batteryAmps: amps, yieldTodayKWh: 0.4, pvWatts: watts),
            chargerDate: now.addingTimeInterval(-120),
            river: river.map { RiverReading(date: now.addingTimeInterval(-300), percent: $0, wattsIn: 0, wattsOut: 0) },
            forecast: nil, array: SolarArray(ratedWatts: 200), now: now
        )
    }

    func power(_ outlook: PowerOutlook) -> CarPlayInput.Power {
        CarPlayInput.Power(
            outlook: outlook, ratedWatts: 200,
            gym: PlaceHit(place: gym, distanceMeters: 1_850),
            site: PlaceHit(place: park, distanceMeters: 2_400)
        )
    }

    @Test func `Today opens with the power row, once power is set up, so it needs no scrolling`() throws {
        var input = CarPlayInput(status: .ready, now: now, origin: origin)
        input.area = .near("Taupō")
        #expect(CarPlayContent.today(input, limits: limits).sections.first?.header == "Near Taupō")

        input.power = power(outlook(state: .float, volts: 13.5, watts: 142, river: 64))
        let list = CarPlayContent.today(input, limits: limits)
        #expect(list.sections.map(\.header) == [nil, "Near Taupō"])
        let section = try #require(list.sections.first)
        #expect(section.items.count == 1)
        let row = try #require(section.items.first)
        #expect(row.text == "No top-up needed")
        #expect(row.detail == "Solar 142 W, house full, River 64%")
        #expect(row.artwork == .spot(symbol: "sun.max.fill"))
        #expect(row.action == .power)
        #expect(row.showsDisclosure)
    }

    @Test func `A top-up that is due sits on a sunlight spot`() {
        let plug = CarPlayContent.powerItem(power(outlook(state: .off, volts: 12.6, watts: 0, river: 80)))
        #expect(plug.text == "Plug in tonight")
        #expect(plug.artwork == .lamp(symbol: "powerplug.fill"))

        let river = CarPlayContent.powerItem(power(outlook(state: .float, volts: 13.5, watts: 60, river: 22)))
        #expect(river.text == "Charge the River")
        #expect(river.artwork == .lamp(symbol: "battery.25percent"))
    }

    @Test func `A row fits the 45 characters a car keeps`() {
        let row = CarPlayContent.powerItem(power(outlook(state: .absorption, volts: 14.2, watts: 1_250, river: 100)))
        #expect((row.detail ?? "").count <= 45)
    }

    @Test func `Nothing heard yet says how Sally hears the van`() {
        let silent = PowerOutlook(charger: nil, chargerDate: nil, river: nil, forecast: nil,
                                  array: SolarArray(ratedWatts: 200), now: now)
        let row = CarPlayContent.powerItem(CarPlayInput.Power(outlook: silent, ratedWatts: 200))
        #expect(row.text == "Not heard from yet")
        #expect(row.detail == "Sally hears the van when you're near it")
        #expect(row.artwork == .spot(symbol: "bolt.fill"))
    }

    func screen(_ power: CarPlayInput.Power?) -> CarPlayList {
        var input = CarPlayInput(status: .ready, now: now, origin: origin)
        input.power = power
        return CarPlayContent.power(input, limits: limits)
    }

    @Test func `The Power list has a bar under each battery and the sun`() throws {
        let list = screen(power(outlook(state: .off, volts: 12.6, watts: 50, river: 80)))
        #expect(list.sections.map(\.header) == ["Plug in tonight", "Where to top up"])
        let rows = list.sections[0].items
        #expect(rows.map(\.text) == ["House battery", "River", "Solar"])
        #expect(rows[0].detail == "Very low, 12.60 V, 2 min ago")
        #expect(rows[0].progress == 0.1)
        #expect(rows[1].detail == "80%, 5 min ago")
        #expect(rows[1].progress == 0.8)
        #expect(rows[2].detail == "50 W now")
        #expect(rows[2].progress == 0.25)
        // They only tell, but read at full strength.
        #expect(rows.allSatisfy { $0.action == .none && $0.isEnabled })
    }

    @Test func `A second line beside a bar fits what the car keeps`() {
        let busy = RiverReading(date: now.addingTimeInterval(-50 * 60), percent: 100, wattsIn: 1_200, wattsOut: 30)
        var input = power(outlook(state: .off, volts: 12.95, watts: 199, river: nil))
        input.outlook = PowerOutlook(
            charger: SolarChargerRecord(state: .off, batteryVolts: 12.95, batteryAmps: 0, yieldTodayKWh: 0.4, pvWatts: 199),
            chargerDate: now.addingTimeInterval(-55 * 60), river: busy,
            forecast: nil, array: SolarArray(ratedWatts: 200), now: now
        )
        let barred = screen(input).sections.flatMap(\.items).filter { $0.progress != nil }
        #expect(barred.count == 3)
        for row in barred {
            #expect((row.detail ?? "").count <= CarPlayItem.barredDetailLength, "\(row.detail ?? "")")
        }
    }

    @Test func `Plugging in puts the powered site first, otherwise the gym`() {
        let plug = screen(power(outlook(state: .off, volts: 12.6, watts: 0, river: 80)))
        #expect(plug.sections[1].items.map(\.text) == [park.name, gym.name])
        #expect(plug.sections[1].items[0].detail == "2.4 km, powered sites")
        #expect(plug.sections[1].items[0].action == .go(.place(park, distanceMeters: 2_400)))

        let river = screen(power(outlook(state: .float, volts: 13.5, watts: 60, river: 22)))
        #expect(river.sections[0].header == "Charge the River")
        #expect(river.sections[1].items.map(\.text) == [gym.name, park.name])
        #expect(river.sections[1].items[0].detail == "1.9 km, charge the River while you shower")
    }

    @Test func `Bulk charging has no house bar, since no level can be read`() throws {
        let list = screen(power(outlook(state: .bulk, volts: 13.9, amps: 8, watts: 180, river: nil)))
        let house = try #require(list.sections[0].items.first)
        #expect(house.detail?.hasPrefix("Charging") == true)
        #expect(house.progress == nil)
    }

    @Test func `Nothing heard says so, and not set up says where to set it up`() {
        let silent = PowerOutlook(charger: nil, chargerDate: nil, river: nil, forecast: nil,
                                  array: SolarArray(ratedWatts: 200), now: now)
        let list = screen(CarPlayInput.Power(outlook: silent, ratedWatts: 200))
        #expect(list.sections[0].header == nil)
        #expect(list.sections[0].items.map(\.text) == ["Not heard from yet"])
        #expect(screen(nil).emptyTitle == "Power is not set up")
    }

    @Test func `Nothing on the power row or list contains an em dash`() {
        let input = power(outlook(state: .off, volts: 12.6, watts: 0, river: 20))
        let list = screen(input)
        let row = CarPlayContent.powerItem(input)
        let words = [row.text, row.detail ?? ""] + list.sections.flatMap { [$0.header ?? ""] + $0.items.flatMap { [$0.text, $0.detail ?? ""] } }
        #expect(words.allSatisfy { !$0.contains("\u{2014}") })
    }
}

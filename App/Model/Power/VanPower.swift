import Foundation
import SallyCore

/// The van's power: what the Victron solar controller and the River 2 Pro last said, the sun
/// forecast where the van is, and the panels, put together as a `PowerOutlook`.
///
/// Readings are kept on the phone (UserDefaults) with the time they were heard, so the last
/// figures and their age survive a relaunch out of range or out of signal. Listening and
/// asking happen only while Sally is open on the phone or in the car (`activate`), more often
/// while a Power screen is.
@Observable
final class VanPower {
    static let shared = VanPower()

    /// A reading and when it was heard.
    struct Heard<Value: Codable & Equatable>: Codable, Equatable {
        let value: Value
        let date: Date
    }

    let victron = VictronListener()
    let ecoFlow = EcoFlowClient()

    private(set) var charger: Heard<SolarChargerRecord>?
    private(set) var monitor: Heard<BatteryMonitorRecord>?
    private(set) var river: RiverReading?
    private(set) var forecast: SolarForecast?
    private(set) var hasVictronKey = false

    /// The roof's panels; the yield share learns from the controller.
    var array: SolarArray {
        didSet { save(array, Keys.array) }
    }

    var isSetUp: Bool { hasVictronKey || ecoFlow.isSetUp }

    /// Who has Sally open: the phone's screen, the car's, or both. Listening runs while anyone does.
    enum Client: Hashable { case phone, car }

    private var clients: Set<Client> = []
    private var active: Bool { !clients.isEmpty }
    private var watchers = 0
    private var asking: Task<Void, Never>?
    private var lastLesson: Date = .distantPast
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let charger = "power.charger"
        static let monitor = "power.monitor"
        static let river = "power.river"
        static let forecast = "power.forecast"
        static let array = "power.array"
    }

    /// 2 × 100 W on the roof, Malin's panels (2026-12-16).
    static let defaultArray = SolarArray(ratedWatts: 200)

    private init() {
        array = Self.load(SolarArray.self, Keys.array, from: defaults) ?? Self.defaultArray
        charger = Self.load(Heard<SolarChargerRecord>.self, Keys.charger, from: defaults)
        monitor = Self.load(Heard<BatteryMonitorRecord>.self, Keys.monitor, from: defaults)
        river = Self.load(RiverReading.self, Keys.river, from: defaults)
        forecast = Self.load(SolarForecast.self, Keys.forecast, from: defaults)
        #if DEBUG
        if let scenario = PowerDebug.scenario {
            PowerDebug.apply(scenario, to: self)
            return
        }
        #endif
        let victronKey = PowerKeys.read(.victron)
        hasVictronKey = victronKey != nil
        victron.setKey(victronKey)
        ecoFlow.setKeys(access: PowerKeys.read(.ecoFlowAccess), secret: PowerKeys.read(.ecoFlowSecret))
        victron.onReading = { [weak self] reading, date in self?.heard(reading, at: date) }
    }

    // MARK: The outlook

    func outlook(now: Date) -> PowerOutlook {
        PowerOutlook(
            charger: charger?.value, chargerDate: charger?.date,
            monitor: monitor?.value, monitorDate: monitor?.date,
            river: river, forecast: forecast, array: array, now: now
        )
    }

    // MARK: Keys

    /// The Victron key as entered, for the setup screen.
    var victronKey: String? { PowerKeys.read(.victron) }
    var ecoFlowAccessKey: String? { PowerKeys.read(.ecoFlowAccess) }
    var ecoFlowSecretKey: String? { PowerKeys.read(.ecoFlowSecret) }

    func setVictronKey(_ hex: String?) {
        PowerKeys.write(hex, to: .victron)
        let stored = PowerKeys.read(.victron)
        hasVictronKey = stored != nil
        victron.setKey(stored)
        if stored == nil {
            charger = nil
            monitor = nil
            defaults.removeObject(forKey: Keys.charger)
            defaults.removeObject(forKey: Keys.monitor)
        }
        if active { victron.start(eager: watchers > 0) }
    }

    func setEcoFlowKeys(access: String?, secret: String?) {
        PowerKeys.write(access, to: .ecoFlowAccess)
        PowerKeys.write(secret, to: .ecoFlowSecret)
        ecoFlow.setKeys(access: PowerKeys.read(.ecoFlowAccess), secret: PowerKeys.read(.ecoFlowSecret))
        if !ecoFlow.isSetUp {
            river = nil
            defaults.removeObject(forKey: Keys.river)
        }
        if active { restartAsking() }
    }

    // MARK: Listening

    /// Sally is open on `client`: listen for the controller and ask the cloud and the forecast.
    func activate(_ client: Client) {
        guard !active else { clients.insert(client); return }
        clients.insert(client)
        #if DEBUG
        if PowerDebug.scenario != nil { return }
        #endif
        victron.start(eager: watchers > 0)
        restartAsking()
    }

    /// Sally has gone from `client`'s screen. Once she is on neither, the radio and the
    /// polling stop.
    func deactivate(_ client: Client) {
        clients.remove(client)
        guard !active else { return }
        victron.stop()
        asking?.cancel()
        asking = nil
    }

    /// The Power screen is open: listen and ask more often.
    func watch() {
        watchers += 1
        if watchers == 1, active { victron.start(eager: true); restartAsking() }
    }

    func unwatch() {
        watchers = max(0, watchers - 1)
        if watchers == 0, active { victron.start(eager: false) }
    }

    private func restartAsking() {
        #if DEBUG
        if PowerDebug.scenario != nil { return }
        #endif
        asking?.cancel()
        asking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.askOnce()
                try? await Task.sleep(for: self.watchers > 0 ? .seconds(20) : .seconds(60))
            }
        }
    }

    private func askOnce() async {
        if ecoFlow.isSetUp, let reading = await ecoFlow.fetch() {
            river = reading
            save(reading, Keys.river)
        }
        let model = AppModel.shared
        if let here = model.location.coordinate ?? model.origin,
           SolarForecastService.isStale(forecast, near: here, now: Date()),
           let fresh = await SolarForecastService.fetch(near: here) {
            forecast = fresh
            save(fresh, Keys.forecast)
        }
    }

    private func heard(_ reading: VictronReadout.Reading, at date: Date) {
        switch reading {
        case .solar(let record):
            let heard = Heard(value: record, date: date)
            charger = heard
            save(heard, Keys.charger)
            learn(from: record, at: date)
        case .battery(let record):
            let heard = Heard(value: record, date: date)
            monitor = heard
            save(heard, Keys.monitor)
        }
    }

    /// Teaches the panels' yield share from the controller's watts, at most once a quarter
    /// hour so one passing cloud cannot drag it far.
    private func learn(from record: SolarChargerRecord, at date: Date) {
        guard date.timeIntervalSince(lastLesson) > 15 * 60,
              let watts = record.pvWatts,
              let hour = forecast?.hour(at: date)
        else { return }
        let next = array.learning(pvWatts: watts, wattsPerSquareMetre: hour.wattsPerSquareMetre, state: record.state)
        if next != array {
            array = next
            lastLesson = date
        }
    }

    /// Sets the panels' rated watts, keeping what the share has learnt.
    func setRatedWatts(_ watts: Double) {
        guard watts > 0, watts != array.ratedWatts else { return }
        array.ratedWatts = watts
    }

    // MARK: Storage

    private func save(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    #if DEBUG
    /// Seeds readings for screenshots; never saved.
    fileprivate func seed(charger: SolarChargerRecord?, river: RiverReading?, forecast: SolarForecast?, keys: Bool) {
        self.charger = charger.map { Heard(value: $0, date: AppClock.now.addingTimeInterval(-40)) }
        self.river = river
        self.forecast = forecast
        hasVictronKey = keys
        ecoFlow.debugPretend(setUp: keys)
    }
    #endif
}

#if DEBUG
/// `-sallyPower <sunny|river|plugin|none>`: invented readings for screenshots, never Malin's.
/// Nothing listens or asks while one is set, and nothing is saved.
enum PowerDebug {
    enum Scenario: String {
        /// Midday, the sun charging hard, the River fine.
        case sunny
        /// The house battery full, the River low.
        case river
        /// Evening, the house battery low, a dull day tomorrow.
        case plugin
        /// Nothing set up.
        case none
    }

    static var scenario: Scenario? {
        LaunchOptions.current.power.flatMap(Scenario.init(rawValue:))
    }

    fileprivate static func apply(_ scenario: Scenario, to power: VanPower) {
        let now = AppClock.now
        let here = LaunchOptions.current.pinnedLocation ?? Coordinate(lat: -38.6857, lon: 176.0702)
        switch scenario {
        case .sunny:
            power.seed(
                charger: SolarChargerRecord(state: .bulk, batteryVolts: 13.62, batteryAmps: 9.8, yieldTodayKWh: 0.62, pvWatts: 142),
                river: RiverReading(date: now.addingTimeInterval(-90), percent: 78, wattsIn: 0, wattsOut: 24, minutesToEmpty: 1840),
                forecast: forecast(today: 880, tomorrow: 820, near: here, now: now), keys: true
            )
        case .river:
            power.seed(
                charger: SolarChargerRecord(state: .float, batteryVolts: 13.5, batteryAmps: 0.6, yieldTodayKWh: 0.91, pvWatts: 18),
                river: RiverReading(date: now.addingTimeInterval(-120), percent: 22, wattsIn: 0, wattsOut: 46, minutesToEmpty: 240),
                forecast: forecast(today: 760, tomorrow: 690, near: here, now: now), keys: true
            )
        case .plugin:
            power.seed(
                charger: SolarChargerRecord(state: .off, batteryVolts: 12.97, batteryAmps: 0, yieldTodayKWh: 0.18, pvWatts: 0),
                river: RiverReading(date: now.addingTimeInterval(-300), percent: 64, wattsIn: 0, wattsOut: 31, minutesToEmpty: 1180),
                forecast: forecast(today: 160, tomorrow: 140, near: here, now: now), keys: true
            )
        case .none:
            power.seed(charger: nil, river: nil, forecast: nil, keys: false)
        }
    }

    /// A clear-sky shape between 6 am and 9 pm, peaking at `today` and `tomorrow` W/m².
    private static func forecast(today: Double, tomorrow: Double, near here: Coordinate, now: Date) -> SolarForecast {
        let midnight = Calendar.newZealand.startOfDay(for: now)
        var hours: [SolarForecast.Hour] = []
        for day in 0..<2 {
            let peak = day == 0 ? today : tomorrow
            for hour in 1...24 {
                let middle = Double(hour) - 0.5
                let share = max(0, sin((middle - 6) / 15 * .pi))
                hours.append(.init(end: midnight.addingTimeInterval(Double(day * 24 + hour) * 3600),
                                   wattsPerSquareMetre: (peak * share).rounded()))
            }
        }
        return SolarForecast(hours: hours, fetched: now, coordinate: here)
    }
}
#endif

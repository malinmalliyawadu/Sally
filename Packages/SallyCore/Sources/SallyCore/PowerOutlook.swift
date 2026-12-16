import Foundation

// MARK: - Power outlook

/// The question Malin asks of his power: do I need to top up, and where? Sally has two stores
/// of charge. The house battery, a 12 V lithium (LiFePO4) battery the roof's panels charge
/// through the Victron controller, and the River 2 Pro, a portable battery he can carry into the
/// gym and plug in while he showers. A powered site charges both overnight.
///
/// Judged from what the devices last said and the sun to come. Pure: pass `now`.
public struct PowerOutlook: Equatable, Sendable {
    /// What the house battery is doing.
    public enum House: Equatable, Sendable {
        /// From a battery monitor, a true percentage.
        case percent(Int)
        /// The charger is in float or storage: the battery is full.
        case full
        /// The charger is in absorption: the last few percent.
        case topping
        /// The charger is pushing in all the sun gives; voltage says little about the level.
        case charging
        /// No charge going in: the level as the resting voltage suggests it.
        case resting(HouseLevel)
    }

    /// The house battery's level from its voltage when nothing is charging it. Lithium iron
    /// phosphate holds a nearly flat voltage from 20 to 90 percent, so these are bands, not
    /// percentages, and Sally says them as words.
    public enum HouseLevel: Int, Comparable, Sendable {
        case veryLow, low, good, full

        public static func < (a: HouseLevel, b: HouseLevel) -> Bool { a.rawValue < b.rawValue }

        /// For a 12.8 V LiFePO4 battery at rest or under a light load.
        public static func at(volts: Double) -> HouseLevel {
            switch volts {
            case 13.25...: .full
            case 13.05..<13.25: .good
            case 12.9..<13.05: .low
            default: .veryLow
            }
        }

        /// The band a battery monitor's percentage falls in.
        public static func at(percent: Int) -> HouseLevel {
            switch percent {
            case 85...: .full
            case 40..<85: .good
            case 20..<40: .low
            default: .veryLow
            }
        }
    }

    public enum Verdict: Equatable, Sendable {
        /// Nothing to know yet: no device set up or none heard from recently.
        case unknown
        /// No top-up needed.
        case fine
        /// Take the River into the gym and charge it there.
        case chargeRiver
        /// Stay somewhere powered tonight: the house battery needs it (the River can ride along).
        case plugIn
    }

    public let house: House?
    /// When the house figures were heard.
    public let houseDate: Date?
    public let houseVolts: Double?
    public let river: RiverReading?
    /// Solar watts now, from the charger.
    public let solarWatts: Int?
    public let yieldTodayWh: Int?
    /// The sun still to come today, and tomorrow's, as watt hours from these panels.
    public let restOfTodayWh: Int?
    public let tomorrowWh: Int?
    public let verdict: Verdict

    /// Readings older than this say nothing about now.
    public static let freshFor: TimeInterval = 6 * 3600
    /// Below this a day's sun will not carry a usual van day of fridge, lights and phones.
    public static let dullDayWh = 400
    /// The River wants a top-up below this.
    public static let riverLowPercent = 30

    public init(
        charger: SolarChargerRecord?, chargerDate: Date?,
        monitor: BatteryMonitorRecord? = nil, monitorDate: Date? = nil,
        river: RiverReading?,
        forecast: SolarForecast?, array: SolarArray,
        now: Date, calendar: Calendar = .newZealand
    ) {
        func fresh(_ date: Date?) -> Bool { date.map { now.timeIntervalSince($0) < Self.freshFor } ?? false }
        let charger = fresh(chargerDate) ? charger : nil
        let monitor = fresh(monitorDate) ? monitor : nil
        let river = fresh(river?.date) ? river : nil

        let house: House?
        if let percent = monitor?.stateOfCharge {
            house = .percent(Int(percent.rounded()))
        } else if let charger {
            switch charger.state {
            case .float, .storage: house = .full
            case .absorption, .repeatedAbsorption, .equalize: house = .topping
            case .bulk where (charger.batteryAmps ?? 0) > 0.5: house = .charging
            default: house = charger.batteryVolts.map { .resting(.at(volts: $0)) }
            }
        } else {
            house = nil
        }
        self.house = house
        houseDate = monitor != nil ? monitorDate : (charger != nil ? chargerDate : nil)
        houseVolts = monitor?.batteryVolts ?? charger?.batteryVolts
        self.river = river
        solarWatts = charger?.pvWatts
        yieldTodayWh = charger?.yieldTodayKWh.map { Int(($0 * 1000).rounded()) }

        let midnight = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: midnight) ?? now
        let tomorrowEnd = calendar.date(byAdding: .day, value: 1, to: tomorrowStart) ?? tomorrowStart
        if let forecast, forecast.covers(now) {
            restOfTodayWh = Int(array.expectedWattHours(sunlight: forecast.sunlight(from: now, to: tomorrowStart)).rounded())
        } else {
            restOfTodayWh = nil
        }
        if let forecast, forecast.covers(tomorrowEnd.addingTimeInterval(-3600)) {
            tomorrowWh = Int(array.expectedWattHours(sunlight: forecast.sunlight(from: tomorrowStart, to: tomorrowEnd)).rounded())
        } else {
            tomorrowWh = nil
        }

        verdict = Self.judge(house: house, river: river, restOfTodayWh: restOfTodayWh, tomorrowWh: tomorrowWh)
    }

    /// The level the house battery is at, as a band, when Sally can say.
    public var houseLevel: HouseLevel? {
        switch house {
        case .percent(let p): .at(percent: p)
        case .full: .full
        case .topping: .full
        case .resting(let level): level
        case .charging, nil: nil
        }
    }

    static func judge(house: House?, river: RiverReading?, restOfTodayWh: Int?, tomorrowWh: Int?) -> Verdict {
        guard house != nil || river != nil else { return .unknown }
        let level: HouseLevel? = switch house {
        case .percent(let p): .at(percent: p)
        case .full, .topping: .full
        case .resting(let level): level
        case .charging, nil: nil
        }
        // Enough sun to come before tomorrow night: what is left of today and all of tomorrow.
        let sunAhead = (restOfTodayWh ?? 0) + (tomorrowWh ?? 0)
        let dullAhead = tomorrowWh.map { $0 < dullDayWh } ?? false
        let houseNeedsPower: Bool = switch level {
        case .veryLow: true
        case .low: dullAhead || (tomorrowWh != nil && sunAhead < 2 * dullDayWh)
        default: false
        }
        if houseNeedsPower { return .plugIn }
        if let river, river.percent < riverLowPercent, !river.isCharging { return .chargeRiver }
        return .fine
    }
}

// MARK: Words

extension PowerOutlook {
    /// "Charge the River", "Plug in tonight", "No top-up needed".
    public var headline: String {
        switch verdict {
        case .unknown: "Not heard from yet"
        case .fine: "No top-up needed"
        case .chargeRiver: "Charge the River"
        case .plugIn: "Plug in tonight"
        }
    }

    /// One sentence on why, from the figures: never a claim the data does not make.
    public var reason: String {
        switch verdict {
        case .unknown:
            return "Sally hears from the solar controller when you're near the van, and from the River when it's on Wi-Fi."
        case .plugIn:
            var text = "The house battery is \(Self.words(houseLevel ?? .low))"
            if let tomorrowWh { text += ", and tomorrow's sun should bring about \(PowerFormat.energy(tomorrowWh))" }
            if river.map({ $0.percent < Self.riverLowPercent }) == true { text += ". A powered site charges the River too" }
            return text + "."
        case .chargeRiver:
            guard let river else { return "" }
            return "It's at \(river.percent)%. Plug it in at the gym while you shower."
        case .fine:
            if case .full = house { return "The house battery is full." }
            if let restOfTodayWh, restOfTodayWh >= Self.dullDayWh {
                return "About \(PowerFormat.energy(restOfTodayWh)) of sun still to come today."
            }
            if let tomorrowWh { return "Tomorrow's sun should bring about \(PowerFormat.energy(tomorrowWh))." }
            if case .charging = house { return "The sun is charging the house battery." }
            return "Both batteries have enough for now."
        }
    }

    /// "very low", "low", "in good shape", "full".
    public static func words(_ level: HouseLevel) -> String {
        switch level {
        case .veryLow: "very low"
        case .low: "low"
        case .good: "in good shape"
        case .full: "full"
        }
    }

    /// How full the house battery is, 0 to 1, for a bar: the shunt's percentage, or the middle
    /// of its band when it is judged from the voltage (never more exact than the band). Nil
    /// while it charges in bulk or has not been heard, when no level can be read.
    public var houseFraction: Double? {
        switch house {
        case .percent(let p): Double(p) / 100
        case .full, .topping: 1
        case .resting(let band):
            switch band {
            case .full: 1
            case .good: 0.65
            case .low: 0.3
            case .veryLow: 0.1
            }
        case .charging, nil: nil
        }
    }

    /// The house battery in a few words: "Full", "Charging", "Good, 13.18 V", "64%".
    public var houseSummary: String? {
        switch house {
        case nil: nil
        case .percent(let p): "\(p)%"
        case .full: "Full"
        case .topping: "Nearly full"
        case .charging: "Charging"
        case .resting(let level):
            switch level {
            case .veryLow: "Very low"
            case .low: "Low"
            case .good: "Good"
            case .full: "Full"
            }
        }
    }
}

/// Watts and watt hours in Sally's voice.
public enum PowerFormat {
    /// "0 W", "142 W", "1.2 kW".
    public static func power(_ watts: Int) -> String {
        if abs(watts) < 1000 { return "\(watts) W" }
        return String(format: "%.1f kW", Double(watts) / 1000)
    }

    /// "40 Wh", "380 Wh", "1.2 kWh". Under a kilowatt hour rounds to 10 Wh.
    public static func energy(_ wattHours: Int) -> String {
        if wattHours < 1000 {
            let tens = Int((Double(wattHours) / 10).rounded()) * 10
            return "\(max(0, tens)) Wh"
        }
        return String(format: "%.1f kWh", Double(wattHours) / 1000)
    }

    /// "13.24 V".
    public static func volts(_ volts: Double) -> String {
        String(format: "%.2f V", volts)
    }

    /// "just now", "4 min ago", "2 h ago", "3 days ago".
    public static func age(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return "just now" }
        return "\(Format.span(minutes: minutes)) ago"
    }
}

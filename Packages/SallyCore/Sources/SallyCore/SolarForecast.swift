import Foundation

// MARK: - Solar forecast

/// The sun forecast for where the van is, hour by hour, from Open-Meteo's
/// `shortwave_radiation` (watts per square metre on flat ground, each the average of the hour
/// before its time). A van's panels lie flat on the roof, so flat-ground light is their light.
public struct SolarForecast: Codable, Equatable, Sendable {
    public struct Hour: Codable, Equatable, Sendable {
        /// The end of the hour the figure averages.
        public let end: Date
        public let wattsPerSquareMetre: Double

        public init(end: Date, wattsPerSquareMetre: Double) {
            self.end = end
            self.wattsPerSquareMetre = wattsPerSquareMetre
        }

        public var start: Date { end.addingTimeInterval(-3600) }
    }

    public let hours: [Hour]
    public let fetched: Date
    public let coordinate: Coordinate

    public init(hours: [Hour], fetched: Date, coordinate: Coordinate) {
        self.hours = hours.sorted { $0.end < $1.end }
        self.fetched = fetched
        self.coordinate = coordinate
    }

    /// From an Open-Meteo answer asked with `hourly=shortwave_radiation&timeformat=unixtime`.
    public init?(openMeteo json: Data, fetched: Date, coordinate: Coordinate) {
        struct Answer: Decodable {
            struct Hourly: Decodable {
                let time: [Double]
                let shortwave_radiation: [Double?]
            }
            let hourly: Hourly
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: json),
              answer.hourly.time.count == answer.hourly.shortwave_radiation.count,
              !answer.hourly.time.isEmpty
        else { return nil }
        let hours = zip(answer.hourly.time, answer.hourly.shortwave_radiation).compactMap { time, radiation in
            radiation.map { Hour(end: Date(timeIntervalSince1970: time), wattsPerSquareMetre: max(0, $0)) }
        }
        self.init(hours: hours, fetched: fetched, coordinate: coordinate)
    }

    /// Sunlight on flat ground between two times, in watt hours per square metre. An hour cut
    /// by either end counts for the part inside.
    public func sunlight(from start: Date, to end: Date) -> Double {
        guard end > start else { return 0 }
        return hours.reduce(0) { total, hour in
            let overlap = min(end, hour.end).timeIntervalSince(max(start, hour.start))
            return overlap > 0 ? total + hour.wattsPerSquareMetre * overlap / 3600 : total
        }
    }

    /// True when the forecast reaches past `date`, so a figure for then means something.
    public func covers(_ date: Date) -> Bool {
        guard let first = hours.first, let last = hours.last else { return false }
        return first.start <= date && date <= last.end
    }

    /// The figure for the hour holding `date`, if the forecast has it.
    public func hour(at date: Date) -> Hour? {
        hours.first { $0.start <= date && date < $0.end }
    }
}

/// The van's panels: how big they are, and how much of the forecast light they turn into
/// charge. The share starts at a usual 0.75 and learns from the charger's own watts.
public struct SolarArray: Codable, Equatable, Sendable {
    /// Rated watts of all the panels together.
    public var ratedWatts: Double
    /// Watts out of the charger for each rated watt, per 1000 W/m² of sun: heat, dirt, wiring,
    /// shade and the charger's own loss together.
    public var yieldShare: Double

    public static let usualShare = 0.75
    static let shareRange = 0.25...1.0

    public init(ratedWatts: Double, yieldShare: Double = SolarArray.usualShare) {
        self.ratedWatts = ratedWatts
        self.yieldShare = yieldShare
    }

    /// Watt hours expected from `sunlight` watt hours per square metre.
    public func expectedWattHours(sunlight: Double) -> Double {
        sunlight * ratedWatts / 1000 * yieldShare
    }

    /// Watts expected under `wattsPerSquareMetre` of sun.
    public func expectedWatts(_ wattsPerSquareMetre: Double) -> Double {
        wattsPerSquareMetre * ratedWatts / 1000 * yieldShare
    }

    /// Learns a little from one reading: the charger's solar watts against the forecast light.
    /// Only in bulk and in good light, because in absorption and float the charger holds back,
    /// and in thin light clouds passing make the ratio noise. Each lesson moves the share a
    /// tenth of the way.
    public func learning(pvWatts: Int, wattsPerSquareMetre: Double, state: ChargerState) -> SolarArray {
        guard state.isBulk, wattsPerSquareMetre >= 300, ratedWatts > 0 else { return self }
        let seen = Double(pvWatts) / (wattsPerSquareMetre * ratedWatts / 1000)
        let clamped = min(max(seen, Self.shareRange.lowerBound), Self.shareRange.upperBound)
        var next = self
        next.yieldShare = yieldShare + (clamped - yieldShare) * 0.1
        return next
    }
}

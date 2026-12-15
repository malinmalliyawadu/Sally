import Foundation
import Observation
import SallyCore

/// Tonight's weather from Open-Meteo (free, no key). Sends nothing but the coordinate rounded
/// to two decimals (about 1 km). Cached for an hour per rounded coordinate; silent when
/// offline, so callers simply show nothing.
@Observable
final class WeatherService {
    /// Overnight summary, 6 pm (or now, if later) to 7 am.
    struct Tonight: Hashable, Sendable {
        let lowCelsius: Int
        /// Highest hourly chance of rain overnight, percent.
        let rainChance: Int
        /// Strongest hourly wind overnight, km/h.
        let windKmh: Int
        /// Monochrome SF Symbol for the worst condition overnight.
        let symbol: String
        /// Plain words: "clear", "rain", "fog".
        let summary: String
    }

    static let shared = WeatherService()
    static let cacheLifetime: TimeInterval = 3600

    private struct Entry {
        let tonight: Tonight
        let fetched: Date
    }

    private var cache: [String: Entry] = [:]
    private var inFlight: Set<String> = []
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// Cached forecast for roughly this place, if any.
    func tonight(near coordinate: Coordinate) -> Tonight? {
        cache[Self.key(coordinate)]?.tonight
    }

    /// Fetches if the cache is empty or stale. Never throws; failures leave the cache alone.
    func refresh(near coordinate: Coordinate) async {
        let key = Self.key(coordinate)
        if let entry = cache[key], Date().timeIntervalSince(entry.fetched) < Self.cacheLifetime { return }
        guard !inFlight.contains(key) else { return }
        inFlight.insert(key)
        defer { inFlight.remove(key) }
        guard let tonight = await fetch(key: key) else { return }
        cache[key] = Entry(tonight: tonight, fetched: Date())
    }

    private static func key(_ c: Coordinate) -> String {
        String(format: "%.2f,%.2f", c.lat, c.lon)
    }

    private func fetch(key: String) async -> Tonight? {
        let parts = key.split(separator: ",")
        guard parts.count == 2 else { return nil }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(parts[0])),
            URLQueryItem(name: "longitude", value: String(parts[1])),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,wind_speed_10m,weather_code"),
            URLQueryItem(name: "timezone", value: "Pacific/Auckland"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        guard let url = components.url,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let forecast = try? JSONDecoder().decode(Forecast.self, from: data)
        else { return nil }
        return Self.summarise(forecast, now: AppClock.now)
    }

    private struct Forecast: Decodable {
        struct Hourly: Decodable {
            let time: [TimeInterval]
            let temperature_2m: [Double?]
            let precipitation_probability: [Int?]
            let wind_speed_10m: [Double?]
            let weather_code: [Int?]
        }

        let hourly: Hourly
    }

    private static func summarise(_ forecast: Forecast, now: Date) -> Tonight? {
        let calendar = Calendar.newZealand
        let startOfDay = calendar.startOfDay(for: now)
        let evening = calendar.date(byAdding: .hour, value: 18, to: startOfDay) ?? now
        // After midnight but before 7 am, "tonight" is the rest of this night.
        let hour = calendar.component(.hour, from: now)
        let windowStart = hour < 7 ? now : max(now, evening)
        let morningBase = hour < 7 ? startOfDay : calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? now
        let windowEnd = calendar.date(byAdding: .hour, value: 7, to: morningBase) ?? now

        let h = forecast.hourly
        var temps: [Double] = []
        var rain: [Int] = []
        var wind: [Double] = []
        var codes: [Int] = []
        for (index, t) in h.time.enumerated() {
            let date = Date(timeIntervalSince1970: t)
            guard date >= windowStart.addingTimeInterval(-1800), date <= windowEnd else { continue }
            if let v = h.temperature_2m[safe: index] ?? nil { temps.append(v) }
            if let v = h.precipitation_probability[safe: index] ?? nil { rain.append(v) }
            if let v = h.wind_speed_10m[safe: index] ?? nil { wind.append(v) }
            if let v = h.weather_code[safe: index] ?? nil { codes.append(v) }
        }
        guard let low = temps.min() else { return nil }
        let worst = codes.max() ?? 0
        let (symbol, summary) = condition(for: worst)
        return Tonight(
            lowCelsius: Int(low.rounded()),
            rainChance: rain.max() ?? 0,
            windKmh: Int((wind.max() ?? 0).rounded()),
            symbol: symbol,
            summary: summary
        )
    }

    /// WMO weather code to a night-time symbol and plain words.
    private static func condition(for code: Int) -> (String, String) {
        switch code {
        case 0: ("moon.stars.fill", "clear")
        case 1, 2: ("cloud.moon.fill", "partly cloudy")
        case 3: ("cloud.fill", "cloudy")
        case 45, 48: ("cloud.fog.fill", "fog")
        case 51...57: ("cloud.drizzle.fill", "drizzle")
        case 61...67, 80...82: ("cloud.rain.fill", "rain")
        case 71...77, 85, 86: ("cloud.snow.fill", "snow")
        case 95...99: ("cloud.bolt.rain.fill", "thunderstorms")
        default: ("cloud.fill", "cloudy")
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

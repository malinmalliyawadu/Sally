import Foundation
import SallyCore

/// Today's and tomorrow's sun from Open-Meteo (free, no key), hour by hour. Sends only the
/// coordinate rounded to two decimals. Fetched at most once an hour, or when the van has
/// moved more than 25 km; silent when offline, when the last forecast stands.
nonisolated enum SolarForecastService {
    static let lifetime: TimeInterval = 3600
    static let moveDistance: Double = 25_000

    /// True when `forecast` is too old or too far from `coordinate` to keep.
    static func isStale(_ forecast: SolarForecast?, near coordinate: Coordinate, now: Date) -> Bool {
        guard let forecast else { return true }
        return now.timeIntervalSince(forecast.fetched) > lifetime
            || Geo.distance(forecast.coordinate, coordinate) > moveDistance
    }

    static func fetch(near coordinate: Coordinate) async -> SolarForecast? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", coordinate.lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", coordinate.lon)),
            URLQueryItem(name: "hourly", value: "shortwave_radiation"),
            URLQueryItem(name: "timezone", value: "Pacific/Auckland"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        guard let url = components.url,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return SolarForecast(openMeteo: data, fetched: Date(), coordinate: coordinate)
    }
}

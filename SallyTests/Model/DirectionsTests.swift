import Foundation
import SallyCore
import Testing
@testable import Sally

/// The one directions rule, shared by the phone and CarPlay: an exact position drives to
/// the point; an approximate pin opens its Google Maps link, else searches for its name in
/// the chosen maps app, and never drives to the approximate point.
@MainActor
struct DirectionsTests {
    let point = Coordinate(lat: -38.65, lon: 176.06)
    let link = "https://maps.google.com/?cid=1234"

    func item(name: String = "Craters of the Moon", coordinate: Coordinate?, accuracy: CoordinateAccuracy, link: String? = nil) -> SavedItem {
        SavedItem(pin: SavedPin(
            key: "test:\(name)", name: name, coordinate: coordinate, googleURL: link,
            source: .googleSavedList, accuracy: accuracy
        ))
    }

    func query(_ url: URL?) throws -> [URLQueryItem] {
        let url = try #require(url)
        return try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    }

    func url(_ route: Directions.Route?) throws -> URL {
        guard case .url(let url) = try #require(route) else {
            Issue.record("Expected a URL route, got \(String(describing: route))")
            throw CancellationError()
        }
        return url
    }

    @Test(arguments: [
        (MapsApp.google, "comgooglemaps://?daddr=-38.65,176.06&directionsmode=driving"),
        (.waze, "waze://?ll=-38.65,176.06&navigate=yes"),
    ])
    func `An exact position drives to the point in Google Maps and Waze`(app: MapsApp, expected: String) throws {
        let exact = item(coordinate: point, accuracy: .exact, link: link)
        #expect(try url(Directions.route(for: exact, in: app, allowsWebLink: true)).absoluteString == expected)
        #expect(Directions.isAvailable(for: exact))
    }

    @Test func `Apple Maps goes straight to the routes with Sally's name, falling back to a daddr link`() {
        let exact = item(name: "Barnett Street Car Park", coordinate: point, accuracy: .exact, link: link)
        let route = Directions.route(for: exact, in: .apple, allowsWebLink: true)
        #expect(route == .appleMaps(
            point, name: "Barnett Street Car Park", fallback: URL(string: "maps://?daddr=-38.65,176.06&dirflg=d")!
        ))
    }

    @Test func `An approximate pin opens its Google Maps link when it has one`() throws {
        let pin = item(coordinate: point, accuracy: .approximate, link: link)
        #expect(try url(Directions.route(for: pin, in: .apple, allowsWebLink: true)).absoluteString == link)
    }

    @Test(arguments: [MapsApp.apple, .google, .waze])
    func `An approximate pin otherwise searches for its name, never the point`(app: MapsApp) throws {
        let pin = item(coordinate: point, accuracy: .approximate, link: link)
        let url = try url(Directions.route(for: pin, in: app, allowsWebLink: false))
        #expect(!url.absoluteString.contains("daddr"))
        #expect(!url.absoluteString.contains("navigate=yes"))
        #expect(try query(url).contains { $0.name == "q" && $0.value == "Craters of the Moon" })
    }

    @Test func `A name search stays near the approximate point`() throws {
        let pin = item(coordinate: point, accuracy: .approximate)
        let items = try query(url(Directions.route(for: pin, in: .apple, allowsWebLink: true)))
        #expect(items.contains(URLQueryItem(name: "sll", value: "-38.65,176.06")))
    }

    @Test func `A pin with no name, no link and no exact point has nowhere to go`() {
        let unnamed = item(name: "", coordinate: point, accuracy: .approximate)
        #expect(!Directions.isAvailable(for: unnamed))
        #expect(Directions.route(for: unnamed, in: .apple, allowsWebLink: true) == nil)
    }

    @Test func `CarPlay uses the same rule without the web link`() throws {
        let pin = item(coordinate: point, accuracy: .approximate, link: link)
        let destination = CarPlayDestination.saved(pin, distanceMeters: 5_000)
        let url = try url(destination.route(in: .apple))
        #expect(url.scheme == "maps")
        #expect(try query(url).contains(URLQueryItem(name: "q", value: "Craters of the Moon")))
    }
}

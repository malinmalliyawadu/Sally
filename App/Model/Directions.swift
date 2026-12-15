import CarPlay
import CoreLocation
import MapKit
import SallyCore
import UIKit

/// The app's single exit to navigation, used by every Directions control on the phone and
/// by CarPlay. One rule, in one place:
///
/// - **Exact position** (a dataset place, a dropped pin, a pinpointed pin): straight to
///   driving directions to the point in the chosen maps app, with no place card first
///   ("Skip the card", Malin, 2026-12-15).
/// - **Approximate or unknown position** (a pin decoded from a Google link, up to a few km
///   off): never the point. The original Google Maps link when there is one and the screen
///   can open web links; otherwise a search for the name in the chosen maps app, centred on
///   the rough point when there is one. Nothing when there is neither a link nor a name.
///
/// Google Maps and Waze are used when chosen in Settings and installed; otherwise, and always
/// for Apple Maps, directions open in Apple Maps.
///
/// Apple Maps goes through a named `MKMapItem` opened with driving directions from the
/// scene that asked (the car's `CPTemplateApplicationScene`, or the phone's window scene),
/// which lands on the route options with Sally's name on the destination. Should Maps report
/// that it could not open it, the `maps://?daddr=...&dirflg=d` URL goes straight to the
/// routes instead, with Maps' own label for the point.
///
/// ```swift
/// Directions.open(place)                    // phone: preferred app, active window scene
/// Directions.open(item)                     // a saved place or own pin
/// Directions.open(destination, from: scene) // CarPlay
/// ```
enum Directions {
    /// How to get somewhere, worked out without opening anything (pure, so it is tested).
    nonisolated enum Route: Equatable, Sendable {
        /// Apple Maps: a named map item straight into driving directions; `fallback` if
        /// Maps reports it could not open it.
        case appleMaps(Coordinate, name: String, fallback: URL)
        /// Any other app, a Google Maps web link, or a name search.
        case url(URL)
    }

    // MARK: Opening

    /// Opens driving directions to a dataset place.
    static func open(_ place: Place, from scene: UIScene? = nil, in app: MapsApp? = nil) {
        let app = installed(app ?? Preferences.shared.mapsApp)
        open(route(to: place.coordinate, named: place.name, in: app), from: scene)
    }

    /// Opens the way to a saved thing, by the rule above.
    static func open(_ item: SavedItem, from scene: UIScene? = nil, in app: MapsApp? = nil) {
        let app = installed(app ?? Preferences.shared.mapsApp)
        let isCar = scene is CPTemplateApplicationScene
        guard let route = route(for: item, in: app, allowsWebLink: !isCar) else { return }
        open(route, from: scene)
    }

    /// Opens the way to anything CarPlay lists, on the car's screen.
    static func open(_ destination: CarPlayDestination, from scene: CPTemplateApplicationScene, in app: MapsApp) {
        guard let route = destination.route(in: app) else { return }
        open(route, from: scene)
    }

    /// The one place anything is opened. `scene` defaults to the phone's active window scene.
    static func open(_ route: Route, from scene: UIScene?) {
        let scene = scene ?? activeWindowScene
        switch route {
        case .appleMaps(let coordinate, let name, let fallback):
            let item = MKMapItem(location: CLLocation(latitude: coordinate.lat, longitude: coordinate.lon), address: nil)
            item.name = name
            item.openInMaps(
                launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving],
                from: scene
            ) { opened in
                guard !opened else { return }
                Task { @MainActor in openURL(fallback, from: scene) }
            }
        case .url(let url):
            openURL(url, from: scene)
        }
    }

    private static func openURL(_ url: URL, from scene: UIScene?) {
        if let car = scene as? CPTemplateApplicationScene {
            car.open(url, options: nil, completionHandler: nil)
        } else {
            UIApplication.shared.open(url)
        }
    }

    private static var activeWindowScene: UIScene? {
        UIApplication.shared.connectedScenes.first { $0 is UIWindowScene && $0.activationState == .foregroundActive }
    }

    /// False only for a pin with no exact position, no name and no link: nowhere to go.
    nonisolated static func isAvailable(for item: SavedItem) -> Bool {
        if item.coordinate != nil, !item.isApproximate { return true }
        return item.googleURL != nil || !item.isUnnamed
    }

    // MARK: Routes, pure

    /// The way to a saved thing in `app`, by the rule above.
    ///
    /// - Parameter allowsWebLink: false on the car's screen, which only opens navigation
    ///   apps, so an approximate pin searches by name there instead of opening its Google
    ///   Maps web link.
    nonisolated static func route(for item: SavedItem, in app: MapsApp, allowsWebLink: Bool) -> Route? {
        if let coordinate = item.coordinate, !item.isApproximate {
            return route(to: coordinate, named: item.name, in: app)
        }
        if allowsWebLink, let google = item.googleURL.flatMap(URL.init(string:)) { return .url(google) }
        guard !item.isUnnamed, let search = nameSearchURL(item.name, near: item.coordinate, in: app) else { return nil }
        return .url(search)
    }

    /// Straight to driving directions to a named coordinate in `app`.
    nonisolated static func route(to coordinate: Coordinate, named name: String, in app: MapsApp) -> Route {
        let ll = "\(coordinate.lat),\(coordinate.lon)"
        return switch app {
        case .apple: .appleMaps(coordinate, name: name, fallback: URL(string: "maps://?daddr=\(ll)&dirflg=d")!)
        case .google: .url(URL(string: "comgooglemaps://?daddr=\(ll)&directionsmode=driving")!)
        case .waze: .url(URL(string: "waze://?ll=\(ll)&navigate=yes")!)
        }
    }

    /// A search for `name` in `app`, centred on `coordinate` when given.
    nonisolated static func nameSearchURL(_ name: String, near coordinate: Coordinate?, in app: MapsApp) -> URL? {
        var components = URLComponents()
        let near = coordinate.map { "\($0.lat),\($0.lon)" }
        var items = [URLQueryItem(name: "q", value: name)]
        switch app {
        case .apple:
            components.scheme = "maps"
            if let near { items.append(URLQueryItem(name: "sll", value: near)) }
        case .google:
            components.scheme = "comgooglemaps"
            if let near { items.append(URLQueryItem(name: "center", value: near)) }
        case .waze:
            components.scheme = "waze"
            if let near { items.append(URLQueryItem(name: "ll", value: near)) }
        }
        components.host = ""
        components.queryItems = items
        return components.url
    }

    // MARK: Apps

    /// True when `app` can be opened on this iPhone. Apple Maps always can.
    static func isInstalled(_ app: MapsApp) -> Bool {
        guard app != .apple, case .url(let url) = route(to: Coordinate(lat: 0, lon: 0), named: "", in: app) else { return true }
        return UIApplication.shared.canOpenURL(url)
    }

    /// `app` when it is installed, otherwise Apple Maps.
    static func installed(_ app: MapsApp) -> MapsApp {
        isInstalled(app) ? app : .apple
    }
}

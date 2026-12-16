import Foundation
import SallyCore

/// Google Places (New), for photos of the places worth seeing. Optional: on only when the build
/// carries a key (`GOOGLE_PLACES_API_KEY` in `Config/Secrets.xcconfig`, which is never
/// committed). Without one, or without signal, Sally shows her bundled Commons photos.
///
/// What Google's terms let Sally keep: a place's Google id, for ever, so it is found once and
/// saved on the phone. Photo names and the photos themselves are never stored: they live in
/// memory for the session.
///
/// What it costs: finding a place (Text Search, ids only) and listing its photos (Place
/// Details, ids only) are free. Each photo downloaded is one Place Details Photos request:
/// 1,000 a month free, then US$7 per 1,000.
actor GooglePlaces {
    static let shared = GooglePlaces(key: Bundle.main.object(forInfoDictionaryKey: "GooglePlacesAPIKey") as? String)

    /// True when the build has a key.
    nonisolated let isEnabled: Bool

    private let key: String
    private let ids: GooglePlaceIDs
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.waitsForConnectivity = false
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    init(key: String?, ids: GooglePlaceIDs = GooglePlaceIDs()) {
        let key = key?.trimmingCharacters(in: .whitespaces) ?? ""
        self.key = key
        self.isEnabled = !key.isEmpty && !key.hasPrefix("$(")
        self.ids = ids
    }

    /// Google's photos of a place, best first, without downloading them (up to ten). Free.
    /// Empty when Google does not know the place, has no photo that suits, or cannot be reached.
    func photos(for place: Place) async -> [GooglePhotoRef] {
        guard isEnabled, let googleID = await googleID(for: place) else { return [] }
        var request = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places/\(googleID)")!)
        sign(&request, fields: "photos")
        guard let data = await fetch(request) else { return [] }
        return GooglePlacesWire.ordered(GooglePlacesWire.photos(from: data))
    }

    /// The picture itself, at most `maxSide` on its long side. One paid request.
    func image(_ photo: GooglePhotoRef, maxSide: Int) async -> Data? {
        guard isEnabled else { return nil }
        var components = URLComponents(string: "https://places.googleapis.com/v1/\(photo.name)/media")!
        components.queryItems = [
            URLQueryItem(name: "maxWidthPx", value: String(maxSide)),
            URLQueryItem(name: "maxHeightPx", value: String(maxSide)),
            URLQueryItem(name: "skipHttpRedirect", value: "true"),
        ]
        var request = URLRequest(url: components.url!)
        sign(&request, fields: nil)
        guard let data = await fetch(request), let uri = GooglePlacesWire.photoURI(from: data) else { return nil }
        return await fetch(URLRequest(url: uri))
    }

    private func googleID(for place: Place) async -> String? {
        if let known = await ids.lookup(place.id) { return known.googleID }
        var request = URLRequest(url: URL(string: "https://places.googleapis.com/v1/places:searchText")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = GooglePlacesWire.searchBody(name: place.name, at: place.coordinate)
        sign(&request, fields: "places.id")
        guard let data = await fetch(request) else { return nil }
        let found = GooglePlacesWire.firstPlaceID(from: data)
        await ids.remember(place.id, googleID: found)
        return found
    }

    private func sign(_ request: inout URLRequest, fields: String?) {
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        if let fields { request.setValue(fields, forHTTPHeaderField: "X-Goog-FieldMask") }
        // Lets a key restricted to Sally's bundle id accept the call.
        if let bundle = Bundle.main.bundleIdentifier { request.setValue(bundle, forHTTPHeaderField: "X-Ios-Bundle-Identifier") }
    }

    private func fetch(_ request: URLRequest) async -> Data? {
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// One of Google's photos of a place: its resource name (good for a while, never stored),
/// its size and who took it.
nonisolated struct GooglePhotoRef: Hashable, Sendable {
    let name: String
    let width: Int
    let height: Int
    /// The photographer as Google names them; empty when Google gives no one.
    let author: String
    let authorURL: URL?
    /// The photo on Google Maps, which the credit must link to.
    let mapsURL: URL?
}

/// The requests and replies of Places (New), as plain functions so they are tested without a key.
nonisolated enum GooglePlacesWire {
    /// About 3 km each way: a place's Google twin must lie in this box round Sally's point.
    static let reach = (lat: 0.027, lon: 0.035)

    static func searchBody(name: String, at c: Coordinate) -> Data {
        let body: [String: Any] = [
            "textQuery": name,
            "pageSize": 1,
            "regionCode": "NZ",
            "locationRestriction": ["rectangle": [
                "low": ["latitude": c.lat - reach.lat, "longitude": c.lon - reach.lon],
                "high": ["latitude": c.lat + reach.lat, "longitude": c.lon + reach.lon],
            ]],
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    static func firstPlaceID(from data: Data) -> String? {
        struct Reply: Decodable { struct Hit: Decodable { let id: String }; let places: [Hit]? }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.places?.first?.id
    }

    static func photos(from data: Data) -> [GooglePhotoRef] {
        struct Reply: Decodable {
            struct Photo: Decodable {
                struct Author: Decodable { let displayName: String?; let uri: String? }
                let name: String
                let widthPx: Int?
                let heightPx: Int?
                let authorAttributions: [Author]?
                let googleMapsUri: String?
            }
            let photos: [Photo]?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return [] }
        return (reply.photos ?? []).map { photo in
            let author = photo.authorAttributions?.first
            return GooglePhotoRef(
                name: photo.name, width: photo.widthPx ?? 0, height: photo.heightPx ?? 0,
                author: author?.displayName ?? "", authorURL: author?.uri.flatMap(URL.init(string:)),
                mapsURL: photo.googleMapsUri.flatMap(URL.init(string:))
            )
        }
    }

    /// The first photo that is big and landscape enough to stand at the top of a screen, else
    /// the first that is at least big, else none. Google lists the place's main photo first.
    static func pick(_ photos: [GooglePhotoRef]) -> GooglePhotoRef? {
        let sized = photos.filter { min($0.width, $0.height) >= 800 }
        return sized.first { photo in
            let aspect = Double(photo.width) / Double(photo.height)
            return aspect >= 1.2 && aspect <= 1.9 && min(photo.width, photo.height) >= 1000
        } ?? sized.first
    }

    /// The photos to swipe through: the pick first, then the others big enough to fill a
    /// screen, in Google's order.
    static func ordered(_ photos: [GooglePhotoRef]) -> [GooglePhotoRef] {
        guard let first = pick(photos) else { return [] }
        return [first] + photos.filter { $0 != first && min($0.width, $0.height) >= 800 }
    }

    static func photoURI(from data: Data) -> URL? {
        struct Reply: Decodable { let photoUri: String? }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.photoUri.flatMap(URL.init(string:))
    }
}

/// Which Google place each of Sally's places is, kept on the phone (Google allows place ids to
/// be stored indefinitely). A place Google did not find is asked about again after 30 days.
actor GooglePlaceIDs {
    struct Entry: Codable {
        let googleID: String?
        let checked: Date
    }

    static let retryNotFound: TimeInterval = 30 * 24 * 3600

    private let url: URL?
    private var entries: [String: Entry]?

    init(url: URL? = GooglePlaceIDs.defaultURL) {
        self.url = url
    }

    static var defaultURL: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "GooglePlaceIDs.json")
    }

    /// The saved answer for a place, or nil when Google should be asked.
    func lookup(_ placeID: String, now: Date = .now) -> Entry? {
        guard let entry = load()[placeID] else { return nil }
        if entry.googleID == nil, now.timeIntervalSince(entry.checked) > Self.retryNotFound { return nil }
        return entry
    }

    func remember(_ placeID: String, googleID: String?, now: Date = .now) {
        var all = load()
        all[placeID] = Entry(googleID: googleID, checked: now)
        entries = all
        if let url, let data = try? JSONEncoder().encode(all) { try? data.write(to: url, options: .atomic) }
    }

    private func load() -> [String: Entry] {
        if let entries { return entries }
        let loaded = url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        entries = loaded
        return loaded
    }
}

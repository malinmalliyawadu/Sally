import ImageIO
import Observation
import SallyCore
import UIKit

/// What a photo slot stands for: a place worth seeing, and its bundled Commons photo if it has one.
nonisolated struct PhotoSubject: Hashable, Sendable {
    let place: Place
    let bundled: PlacePhoto?

    /// A slot for a place only when it is a sight with a bundled photo, or Google has already
    /// said it has one. A screen lays itself out around this, so it never changes under him.
    @MainActor static func forPlace(_ place: Place) -> PhotoSubject? {
        let bundled = PhotoCatalog.shared.photo(for: place.id)
        guard bundled != nil || PlacePictures.shared.googleHasPhoto(place) else { return nil }
        return PhotoSubject(place: place, bundled: bundled)
    }
}

/// One photo of a place, before its pixels are loaded.
nonisolated enum PhotoItem: Hashable, Sendable {
    /// Openly licensed, from Wikimedia Commons, bundled with the app.
    case bundled(PlacePhoto)
    /// One of Google's photos of the place, downloaded when shown.
    case google(GooglePhotoRef)

    /// Its size in pixels as Sally holds it: a Google photo comes at most `PlacePictures.maxSide`.
    var width: Int? { size?.width }
    var height: Int? { size?.height }

    private var size: (width: Int, height: Int)? {
        switch self {
        case .bundled(let photo):
            guard let width = photo.width, let height = photo.height else { return nil }
            return (width, height)
        case .google(let ref):
            guard ref.width > 0, ref.height > 0 else { return nil }
            let scale = min(1, Double(PlacePictures.maxSide) / Double(max(ref.width, ref.height)))
            return (Int((Double(ref.width) * scale).rounded()), Int((Double(ref.height) * scale).rounded()))
        }
    }

    /// "Photo: <who>, <licence or Google Maps>".
    var credit: String {
        switch self {
        case .bundled(let photo): "Photo: \(photo.credit)"
        case .google(let ref): ref.author.isEmpty ? "Photo: Google Maps" : "Photo: \(ref.author), Google Maps"
        }
    }

    /// Just who took it, for a credit too small for the licence.
    var photographer: String {
        switch self {
        case .bundled(let photo): photo.author
        case .google(let ref): ref.author.isEmpty ? "Google Maps" : ref.author
        }
    }

    /// Where the credit leads: the photo's page on Commons, or the photo on Google Maps.
    var link: URL? {
        switch self {
        case .bundled(let photo): URL(string: photo.page)
        case .google(let ref): ref.mapsURL
        }
    }

    var linkHint: String {
        switch self {
        case .bundled: "Opens the photo on Wikimedia Commons"
        case .google: "Opens the photo on Google Maps"
        }
    }
}

/// A photo with its pixels at hand, ready to decode.
nonisolated enum PlacePicture: Hashable, Sendable {
    case bundled(PlacePhoto)
    case google(GooglePhoto)
}

/// A Google photo held in memory: never written to disk, as Google's terms ask.
nonisolated struct GooglePhoto: Hashable, Sendable {
    let ref: GooglePhotoRef
    let data: Data
}

/// Which photos stand for each place this session. The first, the lead, is Google's best photo
/// when Google has one and it arrives in time, else the bundled Commons photo; it is decided once
/// a session, so a row, the map card and the detail screen all show the same picture and credit.
/// The detail screen then lets him swipe through the rest: Google's other photos, then the
/// Commons one.
///
/// Asking Google which photos a place has is free, so rows ask as they appear (`prefetch`).
/// Each photo is a paid download, made only when it is shown and kept in memory only.
@Observable
final class PlacePictures {
    static let shared = PlacePictures()

    /// How long a slot holding a bundled photo waits for Google before showing the bundled one.
    static let patience: Duration = .seconds(2.5)
    nonisolated static let maxSide = 1920

    /// Google's photos per place, best first; empty when it has none.
    private(set) var google: [String: [GooglePhotoRef]] = [:]
    /// The photo each place leads with this session, once decided.
    private(set) var lead: [String: PhotoItem] = [:]

    @ObservationIgnored private var asking: [String: Task<[GooglePhotoRef], Never>] = [:]
    @ObservationIgnored private var leading: [String: Task<PhotoItem?, Never>] = [:]
    @ObservationIgnored private var loading: [String: Task<GooglePhoto?, Never>] = [:]
    @ObservationIgnored private let loaded = NSCache<NSString, Box>()
    @ObservationIgnored private let client: GooglePlaces

    private final class Box {
        let photo: GooglePhoto
        init(_ photo: GooglePhoto) { self.photo = photo }
    }

    init(client: GooglePlaces = .shared) {
        self.client = client
        loaded.totalCostLimit = 120 * 1024 * 1024
    }

    /// True once Google has said it has a photo for this place.
    func googleHasPhoto(_ place: Place) -> Bool {
        !(google[place.id] ?? []).isEmpty
    }

    /// Asks Google, for free, which photos a sight has, so a detail opened next can stand one at
    /// the top. Quiet when offline, without a key, or already asked.
    func prefetch(_ place: Place) {
        _ = ask(place)
    }

    /// The lead photo for a slot, decided once per place per session, waiting at most `patience`
    /// for Google when there is a bundled photo to fall back on.
    func lead(for subject: PhotoSubject) async -> PhotoItem? {
        let id = subject.place.id
        if let decided = lead[id] { return decided }
        let fallback = subject.bundled.map(PhotoItem.bundled)
        let google = leading[id] ?? {
            let task = Task { () -> PhotoItem? in
                guard let ref = await ask(subject.place)?.value.first, await load(ref) != nil else { return nil }
                return .google(ref)
            }
            leading[id] = task
            return task
        }()
        let chosen: PhotoItem?
        if let fallback {
            chosen = await Self.first(of: google, orAfter: Self.patience, fallback: fallback)
        } else {
            chosen = await google.value
        }
        if let decided = lead[id] { return decided }
        if let chosen { lead[id] = chosen }
        return chosen
    }

    /// Every photo of the place after its lead, in the order to swipe through them: Google's
    /// others, then the Commons photo if the lead is Google's.
    func others(for subject: PhotoSubject) -> [PhotoItem] {
        guard let first = lead[subject.place.id] else { return [] }
        var items = (google[subject.place.id] ?? []).map(PhotoItem.google).filter { $0 != first }
        if case .google = first, let bundled = subject.bundled { items.append(.bundled(bundled)) }
        return items
    }

    /// The photo's pixels: at once for a bundled one, a download for Google's.
    func picture(for item: PhotoItem) async -> PlacePicture? {
        switch item {
        case .bundled(let photo): return .bundled(photo)
        case .google(let ref): return await load(ref).map(PlacePicture.google)
        }
    }

    /// The pixels if they are already in memory.
    func pictureIfLoaded(_ item: PhotoItem) -> PlacePicture? {
        switch item {
        case .bundled(let photo): .bundled(photo)
        case .google(let ref): loaded.object(forKey: ref.name as NSString).map { .google($0.photo) }
        }
    }

    /// The credit for a slot: its lead once decided, the bundled photo's before that, so a
    /// one-line credit never changes height.
    func credit(for subject: PhotoSubject) -> String? {
        (lead[subject.place.id] ?? subject.bundled.map(PhotoItem.bundled))?.credit
    }

    /// Just who took a slot's photo, for a credit too small for the licence.
    func photographer(for subject: PhotoSubject) -> String? {
        (lead[subject.place.id] ?? subject.bundled.map(PhotoItem.bundled))?.photographer
    }

    private func load(_ ref: GooglePhotoRef) async -> GooglePhoto? {
        let key = ref.name as NSString
        if let hit = loaded.object(forKey: key) { return hit.photo }
        let task = loading[ref.name] ?? {
            let task = Task { [client] () -> GooglePhoto? in
                guard let data = await client.image(ref, maxSide: Self.maxSide) else { return nil }
                return GooglePhoto(ref: ref, data: data)
            }
            loading[ref.name] = task
            return task
        }()
        let photo = await task.value
        loading[ref.name] = nil
        if let photo { loaded.setObject(Box(photo), forKey: key, cost: photo.data.count) }
        return photo
    }

    /// Google's lead if it is ready within `patience`, else the fallback, without waiting for
    /// the download to finish: it carries on and is kept for the gallery.
    private static func first(
        of google: Task<PhotoItem?, Never>, orAfter patience: Duration, fallback: PhotoItem
    ) async -> PhotoItem {
        final class Once { var done = false }
        let once = Once()
        return await withCheckedContinuation { continuation in
            Task {
                let item = await google.value
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: item ?? fallback)
            }
            Task {
                try? await Task.sleep(for: patience)
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: fallback)
            }
        }
    }

    private func ask(_ place: Place) -> Task<[GooglePhotoRef], Never>? {
        guard client.isEnabled, place.sight != nil else { return nil }
        if let task = asking[place.id] { return task }
        guard Connectivity.shared.isOnline else { return nil }
        let task = Task { [client] () -> [GooglePhotoRef] in
            let refs = await client.photos(for: place)
            google[place.id] = refs
            return refs
        }
        asking[place.id] = task
        return task
    }
}

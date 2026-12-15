import ImageIO
import SwiftUI
import UIKit

/// One openly licensed photo of a place, bundled with the app, with the credit its licence asks for.
nonisolated struct PlacePhoto: Decodable, Hashable, Sendable {
    let placeID: String
    /// File name in `Photos/`, without the extension.
    let file: String
    let author: String
    /// "CC BY-SA 4.0", "Public domain".
    let licence: String
    let licenceURL: String?
    /// The photo's page on Wikimedia Commons.
    let page: String

    /// "Linus Molteno, CC BY-SA 4.0".
    var credit: String { "\(author), \(licence)" }

    var url: URL? {
        Bundle.main.url(forResource: file, withExtension: "heic", subdirectory: "Photos")
            ?? Bundle.main.url(forResource: file, withExtension: "heic")
    }
}

/// The bundled photos, by place id. The index is small and read once, on first use; the
/// pictures decode off the main thread at the size they are shown.
final class PhotoCatalog {
    static let shared = PhotoCatalog()

    private struct File: Decodable {
        let photos: [PlacePhoto]
    }

    /// Every photo, in file order, for the credits list.
    let photos: [PlacePhoto]
    private let byPlace: [String: PlacePhoto]
    private let decoded = NSCache<NSString, UIImage>()

    init(bundle: Bundle = .main) {
        let file = bundle.url(forResource: "photos", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(File.self, from: $0) }
        photos = file?.photos ?? []
        byPlace = Dictionary(photos.map { ($0.placeID, $0) }, uniquingKeysWith: { first, _ in first })
        decoded.countLimit = 60
    }

    func photo(for placeID: String) -> PlacePhoto? { byPlace[placeID] }

    /// A picture already decoded at this size, so a row scrolled back to never flashes.
    func cached(_ photo: PlacePhoto, maxPixels: Int) -> UIImage? {
        decoded.object(forKey: Self.key(photo, maxPixels))
    }

    func image(_ photo: PlacePhoto, maxPixels: Int) async -> UIImage? {
        if let hit = cached(photo, maxPixels: maxPixels) { return hit }
        guard let url = photo.url, let image = await Self.decode(url, maxPixels: maxPixels) else { return nil }
        decoded.setObject(image, forKey: Self.key(photo, maxPixels))
        return image
    }

    private static func key(_ photo: PlacePhoto, _ maxPixels: Int) -> NSString {
        "\(photo.file)-\(maxPixels)" as NSString
    }

    @concurrent
    private nonisolated static func decode(_ url: URL, maxPixels: Int) async -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

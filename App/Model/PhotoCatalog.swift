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
    /// The file's size in pixels.
    let width: Int?
    let height: Int?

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
        // About a full-screen header and two screens of list rows.
        decoded.totalCostLimit = 160 * 1024 * 1024
    }

    func photo(for placeID: String) -> PlacePhoto? { byPlace[placeID] }

    /// A picture already decoded at this size, so a row scrolled back to never flashes.
    func cached(_ picture: PlacePicture, maxPixels: Int) -> UIImage? {
        decoded.object(forKey: Self.key(picture, maxPixels))
    }

    func image(_ picture: PlacePicture, maxPixels: Int) async -> UIImage? {
        if let hit = cached(picture, maxPixels: maxPixels) { return hit }
        guard let image = await Self.decode(picture, maxPixels: maxPixels) else { return nil }
        let bytes = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        decoded.setObject(image, forKey: Self.key(picture, maxPixels), cost: bytes)
        return image
    }

    func image(_ photo: PlacePhoto, maxPixels: Int) async -> UIImage? {
        await image(.bundled(photo), maxPixels: maxPixels)
    }

    /// The longest side to decode so a picture of `width` by `height` fills `size` points,
    /// cropped like `scaledToFill`, at the screen's `scale`: never more than the file holds,
    /// and rounded up to a step so a frame that changes by a point does not decode again.
    static func pixelsToFill(width: Int?, height: Int?, size: CGSize, scale: CGFloat) -> Int {
        guard size.width > 0, size.height > 0 else { return 0 }
        let long = CGFloat(max(width ?? 0, height ?? 0))
        let needed: CGFloat
        if let width, let height, width > 0, height > 0 {
            needed = max(size.width / CGFloat(width), size.height / CGFloat(height)) * long * scale
        } else {
            needed = max(size.width, size.height) * scale * 1.5
        }
        let stepped = (needed / 120).rounded(.up) * 120
        return Int(long > 0 ? min(stepped, long) : stepped)
    }

    private static func key(_ picture: PlacePicture, _ maxPixels: Int) -> NSString {
        switch picture {
        case .bundled(let photo): "\(photo.file)-\(maxPixels)" as NSString
        case .google(let photo): "google:\(photo.ref.name)-\(maxPixels)" as NSString
        }
    }

    @concurrent
    private nonisolated static func decode(_ picture: PlacePicture, maxPixels: Int) async -> UIImage? {
        let source: CGImageSource? = switch picture {
        case .bundled(let photo): photo.url.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
        case .google(let photo): CGImageSourceCreateWithData(photo.data as CFData, nil)
        }
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

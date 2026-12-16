import SallyCore
import SwiftUI
import UIKit

/// Draws list-row artwork for the car's screen, in the poster's flat inks, as the phone's
/// tiles draw it:
/// - `.spot`: an ink spot with a paper pictogram (`ServiceTile`, ink tone);
/// - `.lamp`: a sunlight spot with an ink pictogram (`ServiceTile`, lamp tone);
/// - `.selected`: a flame spot with a paper pictogram, the chosen pin on the map;
/// - `.photo`: the place's lead photo in a rounded square (`PlaceTile`): the one the phone shows
///   this session (`PlacePictures`), Google's when it has one, else the bundled Commons photo.
///   Small and uncredited, as Google allows for a thumbnail whose credited photo is on the phone.
///
/// Images are drawn at exactly `size`: `CPListItem.maximumImageSize` for rows, the
/// point-of-interest pin sizes for the map; at the car display's own scale
/// (`CPInterfaceController.carTraitCollection.displayScale`, never the phone's), as the
/// CarPlay Developer Guide asks. Flat colour only: no gradients, no shadows.
///
/// Each image carries a light and a dark rendering in one `UIImageAsset`, so CarPlay picks
/// the right one when the car switches appearance without Sally rebuilding anything. The
/// ink spot lifts to the phone's dark ink on a dark screen, as `ServiceTile` does.
///
/// Photos decode off the main thread. Until one has, its row shows the place's spot, and
/// `photoDidLoad` runs once it is ready so the lists can swap it in.
///
/// Pins on the map are drawn as the phone's map markers (`MarkerSpot`): the same discs inside
/// a paper ring (an ink ring round a lamp), and the same inks on a light or a dark map, so a
/// pin keeps its edge on any map without a shadow.
///
/// Every image is cached, so updating a list as the van moves draws nothing new.
@MainActor
final class CarPlayArtworkRenderer {
    /// Rows in a list, or pins on the map.
    enum Use {
        case row
        case pin
    }

    let size: CGSize
    let scale: CGFloat
    let use: Use
    /// Runs when a photo has decoded and `image(for:)` will now return it.
    var photoDidLoad: (() -> Void)?

    private let photos: PhotoCatalog
    private let pictures: PlacePictures
    private let places: (String) -> Place?
    private var cache: [CarPlayArtwork: UIImage] = [:]
    /// Photos asked for once each: decoding or decoded, or failed and left as their spot.
    private var requested: Set<String> = []

    init(
        size: CGSize, scale: CGFloat, use: Use = .row, photos: PhotoCatalog = .shared, pictures: PlacePictures = .shared,
        places: @escaping (String) -> Place? = { AppModel.shared.place(id: $0) }
    ) {
        self.size = size
        self.scale = max(1, scale)
        self.use = use
        self.photos = photos
        self.pictures = pictures
        self.places = places
    }

    func image(for artwork: CarPlayArtwork) -> UIImage? {
        if let cached = cache[artwork] { return cached }
        switch artwork {
        case .spot(let symbol):
            let fill = use == .pin ? (Ink.keyInk, Ink.keyInk) : (Ink.spotLight, Ink.spotDark)
            let image = spot(symbol, fill: fill, glyph: Ink.paper, ring: Ink.paper)
            cache[artwork] = image
            return image
        case .lamp(let symbol):
            let image = spot(symbol, fill: (Ink.sunlight, Ink.sunlight), glyph: Ink.keyInk, ring: Ink.keyInk)
            cache[artwork] = image
            return image
        case .selected(let symbol):
            let image = spot(symbol, fill: (Ink.flame, Ink.flame), glyph: Ink.paper, ring: Ink.paper)
            cache[artwork] = image
            return image
        case .photo(let placeID, let symbol):
            loadPhoto(placeID, as: artwork)
            return image(for: .spot(symbol: symbol))
        }
    }

    // MARK: Drawing

    /// The phone's measures, as fractions of the side so every car keeps the proportions:
    /// `ServiceTile` small is a 42 pt spot with an 18 pt bold pictogram, and `PlaceTile`
    /// rounds a photo's corners by 0.26 of its side.
    private enum Measure {
        static let glyph: CGFloat = 18.0 / 42.0
        static let photoRadius: CGFloat = 0.26
        /// `MarkerSpot`'s 2 pt paper ring on a 34 pt marker.
        static let ring: CGFloat = 2.0 / 34.0
    }

    private enum Ink {
        static let spotLight = UIColor(Color.keyInk)
        static let spotDark = UIColor(Color.keyInkRule)
        static let sunlight = UIColor(Color.sunlight)
        static let flame = UIColor(Color.flame)
        static let keyInk = UIColor(Color.keyInk)
        static let paper = UIColor(Color.paper)
    }

    private var square: CGRect {
        let side = min(size.width, size.height)
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    /// A round spot of flat ink with a pictogram centred on it; on the map, inside a ring.
    private func spot(_ symbol: String, fill: (light: UIColor, dark: UIColor), glyph: UIColor, ring: UIColor) -> UIImage? {
        let rect = square
        guard rect.width > 0,
              let pictogram = symbolImage(symbol, pointSize: rect.width * Measure.glyph, color: glyph) else { return nil }
        let inset = use == .pin ? rect.width * Measure.ring : 0
        return appearances { style in
            render { _ in
                if use == .pin {
                    ring.setFill()
                    UIBezierPath(ovalIn: rect).fill()
                }
                (style == .dark ? fill.dark : fill.light).setFill()
                UIBezierPath(ovalIn: rect.insetBy(dx: inset, dy: inset)).fill()
                Self.drawCentered(pictogram, in: rect)
            }
        }
    }

    /// A photo filling a rounded square, cropped to its centre.
    private func photoTile(_ picture: UIImage) -> UIImage? {
        let rect = square
        guard rect.width > 0, picture.size.width > 0, picture.size.height > 0 else { return nil }
        let fill = max(rect.width / picture.size.width, rect.height / picture.size.height)
        let drawn = CGSize(width: picture.size.width * fill, height: picture.size.height * fill)
        let frame = CGRect(x: rect.midX - drawn.width / 2, y: rect.midY - drawn.height / 2, width: drawn.width, height: drawn.height)
        let image = render { _ in
            UIBezierPath(roundedRect: rect, cornerRadius: rect.width * Measure.photoRadius).addClip()
            picture.draw(in: frame)
        }
        // A photo is the same in both appearances; registering both keeps it in one asset.
        return appearances { _ in image }
    }

    private func loadPhoto(_ placeID: String, as artwork: CarPlayArtwork) {
        guard !requested.contains(placeID) else { return }
        let bundled = photos.photo(for: placeID)
        let place = places(placeID)
        guard bundled != nil || place != nil else { return }
        requested.insert(placeID)
        let pixels = Int((square.width * scale).rounded(.up))
        Task { [weak self, photos, pictures] in
            let item = if let place {
                await pictures.lead(for: PhotoSubject(place: place, bundled: bundled))
            } else {
                bundled.map(PhotoItem.bundled)
            }
            guard let item, let source = await pictures.picture(for: item),
                  let picture = await photos.image(source, maxPixels: max(pixels * 2, 1)),
                  let self, let tile = self.photoTile(picture) else { return }
            self.cache[artwork] = tile
            self.photoDidLoad?()
        }
    }

    /// One image holding a rendering per appearance, at the car's scale.
    private func appearances(_ draw: (UIUserInterfaceStyle) -> UIImage?) -> UIImage? {
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            guard let image = draw(style) else { return nil }
            asset.register(image, with: traits(style))
        }
        return asset.image(with: traits(.light))
    }

    private func traits(_ style: UIUserInterfaceStyle) -> UITraitCollection {
        UITraitCollection { traits in
            traits.userInterfaceStyle = style
            traits.displayScale = scale
        }
    }

    private func symbolImage(_ symbol: String, pointSize: CGFloat, color: UIColor) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .bold)
        return UIImage(systemName: symbol, withConfiguration: configuration)?
            .withTintColor(color, renderingMode: .alwaysOriginal)
    }

    private func render(_ actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image(actions: actions)
            .withRenderingMode(.alwaysOriginal)
    }

    /// Centres a pictogram optically: on its own bounds, not its baseline.
    private static func drawCentered(_ image: UIImage, in rect: CGRect) {
        let size = image.size
        let origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        image.draw(in: CGRect(origin: origin, size: size))
    }
}

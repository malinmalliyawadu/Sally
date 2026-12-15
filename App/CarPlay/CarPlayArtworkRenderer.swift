import SwiftUI
import UIKit

/// Draws list-row artwork for the car's screen: the blue service tile (the phone's
/// `ServiceTile`, small size, scaled to the row) and plain pictograms.
///
/// Images are drawn at exactly `CPListItem.maximumImageSize`, at the car display's own scale
/// (`CPInterfaceController.carTraitCollection.displayScale`, never the phone's), as the
/// CarPlay Developer Guide asks. Flat colour only: no gradients, no shadows.
///
/// Service tiles are sign sheeting, so they are the same in light and dark, like a real
/// sign; the white keyline keeps the blue edge crisp on both backgrounds. Plain pictograms
/// carry a light and a dark rendering in one `UIImageAsset`, so CarPlay picks the right one
/// when the car switches appearance without Sally rebuilding anything.
///
/// Every image is cached, so updating a list as the van moves draws nothing new.
@MainActor
final class CarPlayArtworkRenderer {
    let size: CGSize
    let scale: CGFloat
    private var cache: [CarPlayArtwork: UIImage] = [:]

    init(size: CGSize, scale: CGFloat) {
        self.size = size
        self.scale = max(1, scale)
    }

    func image(for artwork: CarPlayArtwork) -> UIImage? {
        if let cached = cache[artwork] { return cached }
        let image: UIImage? = switch artwork {
        case .serviceTile(let symbol): tile(symbol, sheeting: Tile.blue)
        case .scenicTile(let symbol): tile(symbol, sheeting: Tile.brown)
        case .glyph(let symbol): glyph(symbol)
        }
        cache[artwork] = image
        return image
    }

    // MARK: Drawing

    /// `ServiceTile` small: 32 pt side, 7 pt radius, keyline 2.5 pt in and 1.25 pt wide,
    /// 14 pt bold pictogram. Every measure scales with the side, so the tile keeps its
    /// proportions in any car.
    private enum Tile {
        static let side: CGFloat = 32
        static let radius: CGFloat = 7
        static let keylineInset: CGFloat = 2.5
        static let keylineWidth: CGFloat = 1.25
        static let glyph: CGFloat = 14
        static let blue = UIColor(Color.signBlue)
        static let brown = UIColor(Color.signBrown)
        static let white = UIColor(Color.signWhite)
    }

    /// A sign tile: blue sheeting for services, brown for scenic places, as on the road.
    private func tile(_ symbol: String, sheeting: UIColor) -> UIImage? {
        let side = min(size.width, size.height)
        guard side > 0 else { return nil }
        let k = side / Tile.side
        let rect = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
        let pictogram = symbolImage(symbol, pointSize: Tile.glyph * k, weight: .bold, color: Tile.white)
        return render { _ in
            sheeting.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: Tile.radius * k).fill()

            let inset = Tile.keylineInset * k
            let lineWidth = Tile.keylineWidth * k
            // Stroke on the centre line of the keyline band so it sits fully inside the inset.
            let keyline = rect.insetBy(dx: inset + lineWidth / 2, dy: inset + lineWidth / 2)
            let keylineRadius = max(0, Tile.radius * k - inset - lineWidth / 2)
            let path = UIBezierPath(roundedRect: keyline, cornerRadius: keylineRadius)
            path.lineWidth = lineWidth
            Tile.white.setStroke()
            path.stroke()

            pictogram.map { Self.drawCentered($0, in: rect) }
        }
    }

    /// A plain pictogram in the legend colour of each appearance, sized like a tile's.
    private func glyph(_ symbol: String) -> UIImage? {
        let side = min(size.width, size.height)
        guard side > 0 else { return nil }
        let rect = CGRect(origin: .zero, size: size)
        let pointSize = side * 0.58
        let asset = UIImageAsset()
        for (style, hex) in [(UIUserInterfaceStyle.light, UInt32(0x14171A)), (.dark, UInt32(0xF2F3F0))] {
            guard let pictogram = symbolImage(symbol, pointSize: pointSize, weight: .semibold, color: UIColor(hex: hex)) else { return nil }
            let image = render { _ in Self.drawCentered(pictogram, in: rect) }
            let traits = UITraitCollection { traits in
                traits.userInterfaceStyle = style
                traits.displayScale = scale
            }
            asset.register(image, with: traits)
        }
        return asset.image(with: UITraitCollection { traits in
            traits.userInterfaceStyle = .light
            traits.displayScale = scale
        })
    }

    private func symbolImage(_ symbol: String, pointSize: CGFloat, weight: UIImage.SymbolWeight, color: UIColor) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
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

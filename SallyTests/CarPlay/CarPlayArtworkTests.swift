import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Sally

/// The car's row images, drawn for real and read back pixel by pixel: round flat spots in the
/// poster's inks, a variant per appearance, photos in rounded squares, at the car's scale.
///
/// Set `TEST_RUNNER_CARPLAY_ART_DIR` to a folder when running the tests to also get every
/// image as a PNG there, to look at.
@MainActor
struct CarPlayArtworkTests {
    let size = CGSize(width: 44, height: 44)
    let scale: CGFloat = 3

    @Test func `A spot is a round of ink with a paper pictogram, lifted on a dark screen`() throws {
        let renderer = CarPlayArtworkRenderer(size: size, scale: scale)
        let image = try #require(renderer.image(for: .spot(symbol: "shower.fill")))
        let light = try variant(image, .light)
        let dark = try variant(image, .dark)
        #expect(light.size == size)
        #expect(light.scale == scale)

        // Just inside the top of the circle: spot ink, clear of the pictogram.
        let rim = CGPoint(x: size.width / 2, y: size.height * 0.08)
        #expect(try pixel(light, at: rim).matches(Color.keyInk))
        #expect(try pixel(dark, at: rim).matches(Color.keyInkRule))
        // The corners are outside the circle.
        #expect(try pixel(light, at: CGPoint(x: 1, y: 1)).alpha == 0)
        // The pictogram is paper.
        #expect(try ink(in: light).contains { $0.matches(Color.paper) })
        save(light, "spot-light")
        save(dark, "spot-dark")
    }

    @Test func `Tonight's camp sits on a sunlight spot with an ink pictogram`() throws {
        let renderer = CarPlayArtworkRenderer(size: size, scale: scale)
        let image = try #require(renderer.image(for: .lamp(symbol: "tent.fill")))
        for style in [UIUserInterfaceStyle.light, .dark] {
            let drawn = try variant(image, style)
            #expect(try pixel(drawn, at: CGPoint(x: size.width / 2, y: size.height * 0.08)).matches(Color.sunlight))
            #expect(try ink(in: drawn).contains { $0.matches(Color.keyInk) })
            save(drawn, "lamp-\(style == .dark ? "dark" : "light")")
        }
    }

    @Test func `The chosen pin is a flame spot with a paper pictogram`() throws {
        let renderer = CarPlayArtworkRenderer(size: size, scale: scale)
        let image = try #require(renderer.image(for: .selected(symbol: "fuelpump.fill")))
        for style in [UIUserInterfaceStyle.light, .dark] {
            let drawn = try variant(image, style)
            #expect(try pixel(drawn, at: CGPoint(x: size.width / 2, y: size.height * 0.08)).matches(Color.flame))
            #expect(try ink(in: drawn).contains { $0.matches(Color.paper) })
            save(drawn, "selected-\(style == .dark ? "dark" : "light")")
        }
    }

    @Test func `A pin is the phone's map marker, ink in a paper ring on any map`() throws {
        let side: CGFloat = 68
        let renderer = CarPlayArtworkRenderer(size: CGSize(width: side, height: side), scale: scale, use: .pin)
        let spot = try #require(renderer.image(for: .spot(symbol: "shower.fill")))
        let lamp = try #require(renderer.image(for: .lamp(symbol: "tent.fill")))
        let edge = CGPoint(x: side / 2, y: 1)
        let inside = CGPoint(x: side / 2, y: side * 0.12)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let drawn = try variant(spot, style)
            #expect(try pixel(drawn, at: edge).matches(Color.paper))
            #expect(try pixel(drawn, at: inside).matches(Color.keyInk))
            let lit = try variant(lamp, style)
            #expect(try pixel(lit, at: edge).matches(Color.keyInk))
            #expect(try pixel(lit, at: inside).matches(Color.sunlight))
            save(drawn, "pin-\(style == .dark ? "dark" : "light")")
        }
    }

    @Test func `A photo stands in as its spot, then arrives in a rounded square`() async throws {
        let catalog = PhotoCatalog.shared
        let photo = try #require(catalog.photos.first, "The app bundles photos")
        let renderer = CarPlayArtworkRenderer(size: size, scale: scale)
        let artwork = CarPlayArtwork.photo(placeID: photo.placeID, symbol: "drop.fill")

        let loaded = AsyncStream<Void> { continuation in
            renderer.photoDidLoad = { continuation.yield() }
        }
        let first = try #require(renderer.image(for: artwork))
        #expect(try pixel(variant(first, .light), at: CGPoint(x: size.width / 2, y: size.height * 0.08)).matches(Color.keyInk))

        var iterator = loaded.makeAsyncIterator()
        _ = await iterator.next()
        let tile = try variant(try #require(renderer.image(for: artwork)), .light)
        #expect(tile.size == size)
        // Corners are rounded off; the middle is picture.
        #expect(try pixel(tile, at: CGPoint(x: 0.5, y: 0.5)).alpha == 0)
        #expect(try pixel(tile, at: CGPoint(x: size.width / 2, y: size.height / 2)).alpha == 255)
        save(tile, "photo")
    }

    // MARK: Helpers

    struct RGBA {
        let red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8

        func matches(_ color: Color, tolerance: Int = 6) -> Bool {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            let expected = [r, g, b].map { Int(($0 * 255).rounded()) }
            return alpha == 255 && zip([red, green, blue].map(Int.init), expected).allSatisfy { abs($0 - $1) <= tolerance }
        }
    }

    private func variant(_ image: UIImage, _ style: UIUserInterfaceStyle) throws -> UIImage {
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = style
            traits.displayScale = scale
        }
        return try #require(image.imageAsset?.image(with: traits))
    }

    /// Every pixel, row by row.
    private func pixels(_ image: UIImage) throws -> (width: Int, data: [RGBA]) {
        let cgImage = try #require(image.cgImage)
        let width = cgImage.width, height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = stride(from: 0, to: bytes.count, by: 4).map {
            RGBA(red: bytes[$0], green: bytes[$0 + 1], blue: bytes[$0 + 2], alpha: bytes[$0 + 3])
        }
        return (width, data)
    }

    private func pixel(_ image: UIImage, at point: CGPoint) throws -> RGBA {
        let (width, data) = try pixels(image)
        let x = Int(point.x * image.scale), y = Int(point.y * image.scale)
        return data[y * width + x]
    }

    private func ink(in image: UIImage) throws -> [RGBA] {
        try pixels(image).data.filter { $0.alpha == 255 }
    }

    private func save(_ image: UIImage, _ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["CARPLAY_ART_DIR"], let data = image.pngData() else { return }
        try? data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}

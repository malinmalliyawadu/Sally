import CoreGraphics
import Foundation
import ImageIO
import SallyCore
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

/// What a poster is of.
nonisolated struct PosterSubject: Hashable, Sendable {
    let id: String
    let name: String
    let coordinate: Coordinate

    init(id: String, name: String, coordinate: Coordinate) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
    }
}

/// Poster art, composed and painted off the main thread, cached in memory and on disk
/// (Caches/Land), so a wall of posters costs one render each, once.
nonisolated enum LandSnapshot {
    /// Bump when the composer, shader or inks change what a poster looks like.
    static let version = 10

    /// The poster as one image, for walls of posters. `size` in points; the skyline sits at 0.4.
    /// `floor` and `van` as on `LandPoster` (Sally parked is 1).
    static func image(subject: PosterSubject, light: LandLight, size: CGSize, scale: CGFloat,
                      floor: CGFloat = 1, van: Double? = nil) async -> CGImage? {
        let vanKey = van.map { "-van\(Int(($0 * 100).rounded()))" } ?? ""
        let key = cacheKey(subject: subject, light: light, size: size, scale: scale, horizon: 0.4, overscan: 0, floor: floor, hill: floor < 1 || van != nil)
            + "-flat" + vanKey
        if let hit = memory.image(key) { return hit }
        if let disk = readPNG(named: key) {
            memory.store(image: disk, key: key)
            return disk
        }
        guard let art = await art(subject: subject, light: light, size: size, scale: scale, horizon: 0.4, overscan: 0,
                                  floor: floor, hill: floor < 1 || van != nil) else { return nil }
        var vanImage: CGImage?
        if van != nil { vanImage = sprinterImage(width: size.width * scale * LandScenery.vanWidth) }
        guard let flat = art.flattened(floor: floor, van: van.map { CGFloat($0) }, vanImage: vanImage) else { return nil }
        memory.store(image: flat, key: key)
        writePNG(flat, named: key)
        return flat
    }

    /// Sally's picture as pixels, for flattened posters.
    private static func sprinterImage(width: CGFloat) -> CGImage? {
        #if canImport(UIKit)
        guard let image = UIImage(named: "Sprinter") else { return nil }
        let size = CGSize(width: width, height: width / LandScenery.vanAspect)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.cgImage
        #else
        return nil
        #endif
    }

    /// The poster in layers. `overscan` widens the art on each side by that fraction of the
    /// width, for pager parallax. `floor` and `hill` tell the composer what will cover the bottom.
    static func art(subject: PosterSubject, light: LandLight, size: CGSize, scale: CGFloat,
                    horizon: CGFloat, overscan: CGFloat, floor: CGFloat = 1, hill: Bool = false) async -> LandArt? {
        await art(subject: subject, light: light, viewFrom: nil, size: size, scale: scale, horizon: horizon, overscan: overscan,
                  floor: floor, hill: hill)
    }

    /// The same composition as `light`'s poster, painted in another light (for "the light
    /// comes up").
    static func art(subject: PosterSubject, light: LandLight, paintedIn other: LandLight, size: CGSize, scale: CGFloat,
                    horizon: CGFloat, overscan: CGFloat, floor: CGFloat = 1, hill: Bool = false) async -> LandArt? {
        await art(subject: subject, light: other, viewFrom: light, size: size, scale: scale, horizon: horizon, overscan: overscan,
                  floor: floor, hill: hill)
    }

    /// The seed and palette variant for a subject: the same on every launch.
    static func variety(_ subject: PosterSubject) -> (seed: Double, variant: Int) {
        let hash = subject.id.hashValueStable
        return (Double(hash % 1000) / 1000, hash / 1000)
    }

    /// The inks a subject's poster is printed in.
    static func inks(subject: PosterSubject, light: LandLight) -> LandInks {
        light.inks(seed: variety(subject).variant, region: LandRegion.of(subject.coordinate))
    }

    private static func art(subject: PosterSubject, light: LandLight, viewFrom: LandLight?, size: CGSize, scale: CGFloat,
                            horizon: CGFloat, overscan: CGFloat, floor: CGFloat, hill: Bool) async -> LandArt? {
        guard size.width >= 8, size.height >= 8 else { return nil }
        let composeLight = viewFrom ?? light
        let key = cacheKey(subject: subject, light: light, size: size, scale: scale, horizon: horizon, overscan: overscan, floor: floor, hill: hill)
            + (viewFrom.map { "-from-" + lightKey($0) } ?? "")
        if let hit = memory.art(key) { return hit }
        return await artist.run(key: key) {
            if let hit = memory.art(key) { return hit }
            guard let engine = await LandEngine.shared() else { return nil }
            let w = Int((size.width * (1 + 2 * overscan) * scale).rounded())
            let h = Int((size.height * scale).rounded())
            if let cached = readArt(named: key, width: w, height: h) {
                memory.store(art: cached, key: key)
                return cached
            }
            let view = composition(subject: subject, light: composeLight, aspect: Double(w) / Double(h),
                                   horizon: Double(horizon), floor: Double(floor), hill: hill, engine: engine)
            let painter = LandPainter(engine: engine)
            let v = variety(subject)
            guard let art = painter.paint(view: view, light: light, width: w, height: h,
                                          options: .init(horizon: Double(horizon), pointScale: Double(scale), seed: v.seed,
                                                         variant: v.variant, region: LandRegion.of(subject.coordinate),
                                                         subject: subject.coordinate))
            else { return nil }
            memory.store(art: art, key: key)
            writeArt(art, named: key)
            return art
        }
    }

    /// The composer's choice for a subject, cached; deterministic, so safe to recompute.
    static func composition(subject: PosterSubject, light: LandLight, aspect: Double, horizon: Double,
                            floor: Double = 1, hill: Bool = false, engine: LandEngine) -> PosterView {
        let key = "\(subject.id)|\(lightKey(light))|\(Int(aspect * 100))|\(Int(horizon * 100))|\(Int(floor * 100))|\(hill)"
        if let hit = compositions.withLock({ $0[key] }) { return hit }
        let composer = PosterComposer(field: engine.field, peaks: engine.peaks)
        let view = composer.compose(.init(subject: LandGrid.point(subject.coordinate), aspect: aspect, horizon: horizon, light: light,
                                          floor: floor, nearHill: hill))
        compositions.withLock { $0[key] = view }
        return view
    }

    // MARK: - Keys and caches

    private static func lightKey(_ l: LandLight) -> String {
        let az = Int((l.sunAzimuth / 10).rounded()) * 10
        let alt = Int((l.sunAltitude / 4).rounded()) * 4
        var s = "\(l.mood.rawValue)\(az)a\(alt)"
        if l.mood == .night, let m = l.moon {
            s += "m\(Int((m.azimuth / 10).rounded()) * 10)a\(Int((m.altitude / 4).rounded()) * 4)i\(Int((m.illumination * 10).rounded()))\(m.isWaxing ? "w" : "n")"
        }
        return s
    }

    private static func cacheKey(subject: PosterSubject, light: LandLight, size: CGSize, scale: CGFloat,
                                 horizon: CGFloat, overscan: CGFloat, floor: CGFloat, hill: Bool) -> String {
        let id = subject.id.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return "v\(version)-\(id)-\(lightKey(light))-\(Int(size.width))x\(Int(size.height))@\(Int(scale))-h\(Int(horizon * 100))"
            + "-o\(Int(overscan * 100))-f\(Int(floor * 100))\(hill ? "h" : "")"
    }

    private static let compositions = OSLockedValue<[String: PosterView]>([:])
    private static let memory = MemoryCache()
    private static let artist = Artist()

    /// One render at a time (they are GPU heavy), and one render per key however many ask.
    private actor Artist {
        private var inFlight: [String: Task<LandArt?, Never>] = [:]
        private var tail: Task<Void, Never>?

        func run(key: String, _ work: @escaping @Sendable () async -> LandArt?) async -> LandArt? {
            if let t = inFlight[key] { return await t.value }
            let previous = tail
            let task = Task.detached(priority: .userInitiated) { () -> LandArt? in
                await previous?.value
                return await work()
            }
            inFlight[key] = task
            tail = Task { _ = await task.value }
            let result = await task.value
            inFlight[key] = nil
            return result
        }
    }

    private final class MemoryCache: @unchecked Sendable {
        private let lock = NSLock()
        private var arts: [String: LandArt] = [:]
        private var images: [String: CGImage] = [:]
        private var order: [String] = []
        private let limit = 24

        func art(_ key: String) -> LandArt? { lock.withLock { arts[key] } }
        func image(_ key: String) -> CGImage? { lock.withLock { images[key] } }
        func store(art: LandArt, key: String) { lock.withLock { arts[key] = art; touch(key) } }
        func store(image: CGImage, key: String) { lock.withLock { images[key] = image; touch(key) } }

        private func touch(_ key: String) {
            order.removeAll { $0 == key }
            order.append(key)
            while order.count > limit {
                let old = order.removeFirst()
                arts[old] = nil
                images[old] = nil
            }
        }
    }

    // MARK: - Disk

    private static let directory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("Land", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private struct ArtMeta: Codable {
        var disc: [Double]?          // x, y, radius, ink r g b, illumination (-1 for the sun), waxing
        var foreground: [Float]
        var view: PosterView
        var scenery: LandScenery?
        var horizon: Double
    }

    private static func writeArt(_ art: LandArt, named key: String) {
        writePNG(art.sky, named: key + "-sky")
        writePNG(art.land, named: key + "-land")
        var disc: [Double]?
        if let d = art.disc {
            disc = [Double(d.center.x), Double(d.center.y), Double(d.radius), Double(d.ink.r), Double(d.ink.g), Double(d.ink.b),
                    d.illumination ?? -1, d.waxing ? 1 : 0] + (d.shadow.map { [Double($0.r), Double($0.g), Double($0.b)] } ?? [])
        }
        let meta = ArtMeta(disc: disc, foreground: [art.foregroundInk.r, art.foregroundInk.g, art.foregroundInk.b], view: art.view, scenery: art.scenery, horizon: Double(art.horizon))
        if let dir = directory, let data = try? JSONEncoder().encode(meta) {
            try? data.write(to: dir.appendingPathComponent(key + ".json"), options: .atomic)
        }
    }

    private static func readArt(named key: String, width: Int, height: Int) -> LandArt? {
        guard let dir = directory,
              let data = try? Data(contentsOf: dir.appendingPathComponent(key + ".json")),
              let meta = try? JSONDecoder().decode(ArtMeta.self, from: data),
              let sky = readPNG(named: key + "-sky"), let land = readPNG(named: key + "-land"),
              sky.width == width, sky.height == height else { return nil }
        var disc: LandArt.Disc?
        if let d = meta.disc, d.count >= 8 {
            disc = LandArt.Disc(center: CGPoint(x: d[0], y: d[1]), radius: d[2],
                                ink: Ink(r: Float(d[3]), g: Float(d[4]), b: Float(d[5])),
                                illumination: d[6] < 0 ? nil : d[6], waxing: d[7] > 0.5,
                                shadow: d.count >= 11 ? Ink(r: Float(d[8]), g: Float(d[9]), b: Float(d[10])) : nil)
        }
        let f = meta.foreground
        let fg = Ink(UInt32((f[0] * 255).rounded()) << 16 | UInt32((f[1] * 255).rounded()) << 8 | UInt32((f[2] * 255).rounded()))
        return LandArt(sky: sky, land: land, disc: disc, foregroundInk: fg, view: meta.view, size: CGSize(width: width, height: height),
                       scenery: meta.scenery, horizon: CGFloat(meta.horizon))
    }

    private static func writePNG(_ image: CGImage, named key: String) {
        guard let dir = directory else { return }
        let url = dir.appendingPathComponent(key + ".png")
        guard let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dst, image, nil)
        CGImageDestinationFinalize(dst)
    }

    private static func readPNG(named key: String) -> CGImage? {
        guard let dir = directory,
              let src = CGImageSourceCreateWithURL(dir.appendingPathComponent(key + ".png") as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

/// A value behind a lock.
nonisolated final class OSLockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func withLock<R>(_ body: (inout Value) -> R) -> R { lock.withLock { body(&value) } }
}

nonisolated extension String {
    /// A hash that is the same on every launch (Swift's `hashValue` is seeded per process).
    var hashValueStable: Int {
        var h: UInt64 = 1_469_598_103_934_665_603
        for b in utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        return Int(truncatingIfNeeded: h & 0x7FFF_FFFF)
    }
}

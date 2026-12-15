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
    static let version = 11

    /// The poster as one image, for walls of posters. `size` in points; the skyline sits at 0.4.
    /// `floor` and `van` as on `LandPoster` (Sally parked is 1).
    static func image(subject: PosterSubject, light: LandLight, size: CGSize, scale: CGFloat,
                      floor: CGFloat = 1, van: Double? = nil) async -> CGImage? {
        let vanKey = van.map { "-van\(Int(($0 * 100).rounded()))" } ?? ""
        let key = cacheKey(subject: subject, light: light, size: size, scale: scale, horizon: 0.4, overscan: 0, floor: floor, hill: floor < 1 || van != nil)
            + "-flat" + vanKey
        if let hit = memory.image(key) { return hit }
        _ = tidied
        if let disk = readPNG(named: key) {
            touch(key, suffixes: [".png"])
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
                    horizon: CGFloat, overscan: CGFloat, floor: CGFloat = 1, hill: Bool = false,
                    priority: PaintPriority = .onScreen) async -> LandArt? {
        await art(subject: subject, light: light, viewFrom: nil, size: size, scale: scale, horizon: horizon, overscan: overscan,
                  floor: floor, hill: hill, priority: priority)
    }

    /// The same composition as `light`'s poster, painted in another light (for "the light
    /// comes up").
    static func art(subject: PosterSubject, light: LandLight, paintedIn other: LandLight, size: CGSize, scale: CGFloat,
                    horizon: CGFloat, overscan: CGFloat, floor: CGFloat = 1, hill: Bool = false,
                    priority: PaintPriority = .onScreen) async -> LandArt? {
        await art(subject: subject, light: other, viewFrom: light, size: size, scale: scale, horizon: horizon, overscan: overscan,
                  floor: floor, hill: hill, priority: priority)
    }

    /// Paints a poster ahead of time, behind anything on screen, so it is ready when it is
    /// asked for. `keep` holds it in memory too (for a page about to be swiped to); otherwise it
    /// only goes to disk (for a light still to come). Does nothing if it is already there.
    static func prepare(subject: PosterSubject, light: LandLight, paintedIn other: LandLight? = nil, size: CGSize, scale: CGFloat,
                        horizon: CGFloat, overscan: CGFloat, floor: CGFloat = 1, hill: Bool = false, keep: Bool) async {
        if let other {
            _ = await art(subject: subject, light: other, viewFrom: light, size: size, scale: scale, horizon: horizon,
                          overscan: overscan, floor: floor, hill: hill, priority: .ahead, keep: keep)
        } else {
            _ = await art(subject: subject, light: light, viewFrom: nil, size: size, scale: scale, horizon: horizon,
                          overscan: overscan, floor: floor, hill: hill, priority: .ahead, keep: keep)
        }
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
                            horizon: CGFloat, overscan: CGFloat, floor: CGFloat, hill: Bool,
                            priority: PaintPriority = .onScreen, keep: Bool = true) async -> LandArt? {
        guard size.width >= 8, size.height >= 8 else { return nil }
        let composeLight = viewFrom ?? light
        let key = cacheKey(subject: subject, light: light, size: size, scale: scale, horizon: horizon, overscan: overscan, floor: floor, hill: hill)
            + (viewFrom.map { "-from-" + lightKey($0) } ?? "")
        if let hit = memory.art(key) { return hit }
        _ = tidied
        // Painted ahead for later: on disk already is enough.
        if !keep, isOnDisk(key) { return nil }
        return await artist.run(key: key, priority: priority) {
            if let hit = memory.art(key) { return hit }
            if !keep, isOnDisk(key) { return nil }
            guard let engine = await LandEngine.shared() else { return nil }
            let w = Int((size.width * (1 + 2 * overscan) * scale).rounded())
            let h = Int((size.height * scale).rounded())
            var clock = PosterStats(key)
            if let cached = readArt(named: key, width: w, height: h) {
                touch(key, suffixes: [".json", "-sky.png", "-land.png", "-depth.png"])
                clock.lap("read")
                clock.report()
                memory.store(art: cached, key: key)
                return cached
            }
            clock.lap("miss")
            let view = composition(subject: subject, light: composeLight, aspect: Double(w) / Double(h),
                                   horizon: Double(horizon), floor: Double(floor), hill: hill, engine: engine)
            clock.lap("compose")
            clock.note(String(format: "view %.4f,%.4f %.1fm b%.2f p%.3f f%.2f x%.2f s%.4f", view.eyeX, view.eyeY, view.eyeMetres,
                              view.bearing, view.pitch, view.verticalFOV, view.exaggeration, view.score))
            let painter = LandPainter(engine: engine)
            let v = variety(subject)
            guard let art = painter.paint(view: view, light: light, width: w, height: h,
                                          options: .init(horizon: Double(horizon), pointScale: Double(scale), seed: v.seed,
                                                         variant: v.variant, region: LandRegion.of(subject.coordinate),
                                                         subject: subject.coordinate), stats: &clock)
            else { return nil }
            if keep { memory.store(art: art, key: key) }
            writeArt(art, named: key)
            clock.lap("save")
            clock.report()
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
    /// Posters on screen go first; posters painted ahead wait for a quiet moment, and one asked
    /// for on screen while waiting moves to the front.
    private actor Artist {
        private struct Job {
            var priority: PaintPriority
            let order: Int
            let work: @Sendable () async -> LandArt?
            var waiting: [CheckedContinuation<LandArt?, Never>] = []
        }

        private var jobs: [String: Job] = [:]
        private var pending: [String] = []
        private var running = false
        private var counter = 0

        func run(key: String, priority: PaintPriority, _ work: @escaping @Sendable () async -> LandArt?) async -> LandArt? {
            await withCheckedContinuation { continuation in
                if var job = jobs[key] {
                    job.priority = max(job.priority, priority)
                    job.waiting.append(continuation)
                    jobs[key] = job
                } else {
                    counter += 1
                    jobs[key] = Job(priority: priority, order: counter, work: work, waiting: [continuation])
                    pending.append(key)
                }
                if !running {
                    running = true
                    Task { await pump() }
                }
            }
        }

        private func pump() async {
            while let key = next() {
                guard let job = jobs[key] else { continue }
                let priority: TaskPriority = job.priority == .onScreen ? .userInitiated : .utility
                let result = await Task.detached(priority: priority) { await job.work() }.value
                for c in jobs[key]?.waiting ?? [] { c.resume(returning: result) }
                jobs[key] = nil
            }
            running = false
        }

        /// The first on-screen job, else the oldest one painted ahead.
        private func next() -> String? {
            guard !pending.isEmpty else { return nil }
            let best = pending.indices.max { a, b in
                let ja = jobs[pending[a]], jb = jobs[pending[b]]
                let pa = ja?.priority ?? .ahead, pb = jb?.priority ?? .ahead
                if pa != pb { return pa < pb }
                return (ja?.order ?? 0) > (jb?.order ?? 0)
            }
            guard let best else { return nil }
            return pending.remove(at: best)
        }
    }

    /// The most recently used posters, up to a budget of decoded pixels (a full-screen poster in
    /// layers is about 30 MB).
    private final class MemoryCache: @unchecked Sendable {
        private let lock = NSLock()
        private var arts: [String: LandArt] = [:]
        private var images: [String: CGImage] = [:]
        private var bytes: [String: Int] = [:]
        private var order: [String] = []
        private var total = 0
        private let budget = 240 * 1_048_576

        func art(_ key: String) -> LandArt? { lock.withLock { arts[key].map { touch(key); return $0 } } }
        func image(_ key: String) -> CGImage? { lock.withLock { images[key].map { touch(key); return $0 } } }
        func store(art: LandArt, key: String) {
            let size = [art.sky, art.land].reduce(0) { $0 + $1.bytesPerRow * $1.height } + (art.depth.map { $0.bytesPerRow * $0.height } ?? 0)
            lock.withLock { arts[key] = art; add(key, size) }
        }
        func store(image: CGImage, key: String) { lock.withLock { images[key] = image; add(key, image.bytesPerRow * image.height) } }

        private func add(_ key: String, _ size: Int) {
            total += size - (bytes[key] ?? 0)
            bytes[key] = size
            touch(key)
            // Always keep the newest, whatever its size.
            while total > budget, order.count > 1 {
                let old = order.removeFirst()
                total -= bytes[old] ?? 0
                arts[old] = nil
                images[old] = nil
                bytes[old] = nil
            }
        }

        private func touch(_ key: String) {
            if let i = order.lastIndex(of: key) { order.remove(at: i) }
            order.append(key)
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
        if let depth = art.depth { writePNG(depth, named: key + "-depth") }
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

    /// Most of the disk cache budget: past it, the posters used longest ago go.
    private static let diskBudget = 500 * 1_048_576

    /// Once a launch, in the background: drops posters from earlier versions of the painter,
    /// then the least recently used until the cache is within its budget.
    private static let tidied: Void = {
        Task.detached(priority: .background) { tidy() }
    }()

    private static func tidy() {
        guard let dir = directory else { return }
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .totalFileAllocatedSizeKey]
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
        let current = "v\(version)-"
        var kept: [(url: URL, date: Date, size: Int)] = []
        for url in files {
            guard url.lastPathComponent.hasPrefix(current) else {
                try? fm.removeItem(at: url)
                continue
            }
            let values = try? url.resourceValues(forKeys: Set(keys))
            kept.append((url, values?.contentModificationDate ?? .distantPast, values?.totalFileAllocatedSize ?? 0))
        }
        var total = kept.reduce(0) { $0 + $1.size }
        for file in kept.sorted(by: { $0.date < $1.date }) where total > diskBudget {
            try? fm.removeItem(at: file.url)
            total -= file.size
        }
    }

    /// Marks a poster's files as just used, so tidying keeps them.
    private static func touch(_ key: String, suffixes: [String]) {
        guard let dir = directory else { return }
        let now = Date()
        for suffix in suffixes {
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: dir.appendingPathComponent(key + suffix).path)
        }
    }

    /// Whether a poster's layers are on disk (without reading them).
    private static func isOnDisk(_ key: String) -> Bool {
        guard let dir = directory else { return false }
        return ["-land.png", "-sky.png", ".json"].allSatisfy {
            FileManager.default.fileExists(atPath: dir.appendingPathComponent(key + $0).path)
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
        let depth = readPNG(named: key + "-depth").flatMap { $0.width == width && $0.height == height ? $0 : nil }
        return LandArt(sky: sky, land: land, depth: depth, disc: disc, foregroundInk: fg, view: meta.view, size: CGSize(width: width, height: height),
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

/// How soon a poster is wanted.
nonisolated enum PaintPriority: Int, Comparable, Sendable {
    /// Painted ahead, for a page not shown yet or a light still to come.
    case ahead
    /// On screen, or about to be.
    case onScreen

    static func < (a: PaintPriority, b: PaintPriority) -> Bool { a.rawValue < b.rawValue }
}

/// How long a poster took, phase by phase, printed with `-sallyPosterStats`.
nonisolated struct PosterStats {
    private let key: String
    private var last = Date()
    private var laps: [String] = []
    private var notes: [String] = []
    private let start = Date()

    init(_ key: String) { self.key = key }

    mutating func lap(_ name: String) {
        guard LaunchOptions.current.posterStats else { return }
        let now = Date()
        laps.append("\(name) \(Int(now.timeIntervalSince(last) * 1000))")
        last = now
    }

    mutating func note(_ text: String) {
        guard LaunchOptions.current.posterStats else { return }
        notes.append(text)
    }

    func report() {
        guard LaunchOptions.current.posterStats else { return }
        print("SALLY_POSTER total \(Int(Date().timeIntervalSince(start) * 1000)) ms: \(laps.joined(separator: ", ")) [\(key)]"
              + notes.map { " " + $0 }.joined())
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

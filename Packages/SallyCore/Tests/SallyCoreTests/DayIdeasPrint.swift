import Foundation
import Testing
@testable import SallyCore

/// Prints Today's ideas for real places and times, for reading as Malin would. Runs only when
/// SALLY_PRINT_IDEAS names an output file.
@Suite("Day ideas printout")
struct DayIdeasPrint {
    static let places: [(String, Coordinate)] = [
        ("Taupō", Coordinate(lat: -38.6857, lon: 176.0702)),
        ("Queenstown", Coordinate(lat: -45.0312, lon: 168.6626)),
        ("Wellington", Coordinate(lat: -41.2865, lon: 174.7762)),
        ("Auckland", Coordinate(lat: -36.8485, lon: 174.7633)),
        ("Milford Sound", Coordinate(lat: -44.6717, lon: 167.9256)),
        ("Punakaiki", Coordinate(lat: -42.1080, lon: 171.3370)),
        ("Cape Reinga", Coordinate(lat: -34.4285, lon: 172.6806)),
        ("Invercargill", Coordinate(lat: -46.4132, lon: 168.3538)),
        ("Desert Road", Coordinate(lat: -39.2870, lon: 175.7480)),
        ("Ashburton", Coordinate(lat: -43.9056, lon: 171.7466)),
        ("Bluff ferry", Coordinate(lat: -46.6000, lon: 168.3420)),
        ("Christchurch", Coordinate(lat: -43.5321, lon: 172.6362)),
        ("Greymouth", Coordinate(lat: -42.4499, lon: 171.2077)),
        ("Tūrangi", Coordinate(lat: -38.99, lon: 175.81)),
    ]

    static func render(_ ideas: [DayIdea]) -> String {
        var out = ""
        for (i, idea) in ideas.enumerated() {
            out += "  \(i + 1). [\(idea.occasion.title)] \(idea.posterTitle)  (\(idea.kindLabel))\n"
            out += "     \(idea.tagline) | \(idea.driveText)\(idea.listNote.map { " | \($0)" } ?? "")\n"
            if let blurb = idea.blurb { out += "     \"\(blurb)\"\n" }
            for step in idea.steps {
                let d = step.distanceFromHeroMeters > 0 ? " [\(Format.distance(step.distanceFromHeroMeters))]" : ""
                out += "     - \(step.role.rawValue): \(step.line)\(d)\(step.advisory.map { " (\($0))" } ?? "")\n"
            }
        }
        return out.isEmpty ? "  (nothing)\n" : out
    }

    @Test func `print ideas`() throws {
        guard let path = ProcessInfo.processInfo.environment["SALLY_PRINT_IDEAS"] else { return }
        let catalog = ShippedData.catalog
        _ = ShippedData.towns
        var out = ""
        for (month, day) in [(12, 16), (7, 15)] {
            for (hour, minute) in [(7, 0), (13, 0), (18, 30), (19, 30), (22, 0)] {
                for (name, origin) in Self.places {
                    let now = nz(2026, month, day, hour, minute)
                    let start = Date()
                    let ideas = DayIdeas.ideas(from: .init(catalog: catalog, origin: origin, now: now, towns: ShippedData.towns), limit: 5)
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    out += "== \(name), \(day)/\(month) \(Format.time(now)) (\(ms) ms)\n" + Self.render(ideas)
                }
            }
        }
        // Fourteen days parked, the app feeding back what led, and from the date alone.
        for (name, origin) in [Self.places[0], Self.places[2], Self.places[9], Self.places[3], Self.places[11], Self.places[1]] {
            out += "\n#### 14 days parked at \(name), 9 am, with history\n"
            var shown: [String: Date] = [:]
            for d in 0..<14 {
                let now = nz(2026, 12, 16 + d, 9)
                let recent = shown.mapValues { Int((now.timeIntervalSince($0) / 86_400).rounded()) }
                let ideas = DayIdeas.ideas(
                    from: .init(catalog: catalog, origin: origin, now: now, recentlyShown: recent, towns: ShippedData.towns), limit: 4
                )
                out += "day \(d + 1): " + ideas.map { "\($0.posterTitle) (\($0.driveText))" }.joined(separator: " | ") + "\n"
                for idea in ideas.prefix(3) { shown[idea.hero.id] = now }
            }
            out += "#### 14 days parked at \(name), 9 am, no history\n"
            for d in 0..<14 {
                let now = nz(2026, 12, 16 + d, 9)
                let ideas = DayIdeas.ideas(from: .init(catalog: catalog, origin: origin, now: now, towns: ShippedData.towns), limit: 4)
                out += "day \(d + 1): " + ideas.map(\.posterTitle).joined(separator: " | ") + "\n"
            }
        }
        try out.write(toFile: path, atomically: true, encoding: .utf8)
    }

    @Test func `print poster titles`() throws {
        guard let path = ProcessInfo.processInfo.environment["SALLY_PRINT_TITLES"] else { return }
        let top = ShippedData.catalog.places.filter { $0.sight != nil }.sorted { $0.notability > $1.notability }.prefix(400)
        var out = ""
        for place in top where place.posterTitle != place.name || true {
            out += "\(place.notability)\t\(place.posterTitle)\t<= \(place.name)\n"
        }
        try out.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

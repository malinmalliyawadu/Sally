import Foundation
import SallyCore

/// Decides whether a map search result is the place a pin names. Pure, so the rules are
/// easy to read and to test.
///
/// A result is accepted only when its name is a convincing match for the pin's name and it
/// lies close to the pin's approximate position: Google's decoded positions are typically
/// about 100 m out and at worst 2 to 3 km, so anything further is a different place with a
/// similar name.
nonisolated enum PinMatching {
    struct Candidate: Sendable {
        let name: String
        let coordinate: Coordinate
    }

    struct Match: Sendable {
        let candidate: Candidate
        let score: Double
        let distance: Double?
    }

    /// Furthest a match may be from an approximate position.
    static let maxDistance: Double = 5_000
    /// Name similarity needed on its own...
    static let strongScore = 0.75
    /// ...or this much when the result is also within `closeDistance`.
    static let fairScore = 0.5
    static let closeDistance: Double = 1_000

    /// Words that say nothing about which place it is.
    private static let stopWords: Set<String> = [
        "the", "a", "an", "and", "of", "at", "on", "in", "nz", "new", "zealand", "ltd", "limited", "co",
    ]

    /// The best acceptable candidate for a pin named `name`, near `near` when known, or nil.
    /// With no position to compare against, only a strong name match that is not ambiguous
    /// (no equally good match more than 20 km away) is accepted.
    static func best(for name: String, near: Coordinate?, among candidates: [Candidate]) -> Match? {
        let scored = candidates.map { candidate in
            Match(
                candidate: candidate, score: similarity(name, candidate.name),
                distance: near.map { Geo.distance($0, candidate.coordinate) }
            )
        }
        let acceptable = scored.filter { match in
            guard let distance = match.distance else { return match.score >= strongScore }
            guard distance <= maxDistance else { return false }
            return match.score >= strongScore || (match.score >= fairScore && distance <= closeDistance)
        }
        let best = acceptable.max { a, b in
            if abs(a.score - b.score) > 0.05 { return a.score < b.score }
            return (a.distance ?? 0) > (b.distance ?? 0)
        }
        guard let best else { return nil }
        if near == nil {
            let rivals = acceptable.filter {
                abs($0.score - best.score) <= 0.05 && Geo.distance($0.candidate.coordinate, best.candidate.coordinate) > 20_000
            }
            if !rivals.isEmpty { return nil }
        }
        return best
    }

    /// For a pin with no name of its own, searched by address: the nearest result within
    /// `maxDistance` of the approximate position (any result when there is none).
    static func bestAddress(near: Coordinate?, among candidates: [Candidate]) -> Match? {
        guard let near else { return candidates.first.map { Match(candidate: $0, score: 1, distance: nil) } }
        return candidates
            .map { Match(candidate: $0, score: 1, distance: Geo.distance(near, $0.coordinate)) }
            .filter { ($0.distance ?? .infinity) <= maxDistance }
            .min { ($0.distance ?? 0) < ($1.distance ?? 0) }
    }

    /// 0...1: how much of the pin's name the candidate's name covers (weighted 0.7), and
    /// how much of the candidate's name is the pin's (0.3). Case, accents and punctuation
    /// are ignored, as are filler words; a word counts when one is a prefix of the other
    /// and both have at least four letters ("Falls" and "Fall", "Hot Pools" and "Hotpools").
    static func similarity(_ pinName: String, _ candidateName: String) -> Double {
        let a = words(pinName)
        let b = words(candidateName)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let joinedA = a.joined(), joinedB = b.joined()
        if joinedA == joinedB { return 1 }
        func covered(_ word: String, by others: [String], joined: String) -> Bool {
            others.contains { other in
                word == other || (min(word.count, other.count) >= 4 && (word.hasPrefix(other) || other.hasPrefix(word)))
            } || (word.count >= 5 && joined.contains(word))
        }
        let coverA = Double(a.filter { covered($0, by: b, joined: joinedB) }.count) / Double(a.count)
        let coverB = Double(b.filter { covered($0, by: a, joined: joinedA) }.count) / Double(b.count)
        return 0.7 * coverA + 0.3 * coverB
    }

    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let cleaned = String(folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " })
        let all = cleaned.split(separator: " ").map(String.init)
        let meaningful = all.filter { !stopWords.contains($0) }
        return meaningful.isEmpty ? all : meaningful
    }
}

import Foundation

// MARK: - Poster titles

/// Short names for poster lettering: "Huka Falls", "Roys Peak", "Cape Reinga". The full name
/// is always kept for everything else (the steps, the detail screen, Maps).
///
/// The rules, in order, each applied only when what is left still names the place:
/// 1. Drop a bracketed aside or anything after " - " or a comma.
/// 2. A dual name ("Cape Reinga/Te Rerenga Wairua Lighthouse Walk", "Wairēinga / Bridal Veil
///    Falls") is kept whole when it fits; when it is too long the half with a feature word
///    in it ("Cape", "Falls", "Lake", "Boulders") is used, else the first half.
/// 3. Drop a trailing generic word: "Track", "Walk", "Walkway", "Loop", "Scenic Reserve",
///    "Carpark" and the like, but only when at least two words remain (so "Kepler Track" and
///    "Heaphy Track" keep theirs) or the remainder is itself a feature ("Huka Falls").
/// Macrons and spelling are never touched.
public enum PosterNames {
    /// Longest title that sets comfortably in two lines at poster size.
    public static let comfortableLength = 24

    /// Well-known short names for a few long, notable names, as the places call themselves.
    static let knownShortNames: [String: String] = [
        "Museum of New Zealand Te Papa Tongarewa": "Te Papa",
        "New Zealand Maritime Museum Hui Te Ananui a Tangaroa": "New Zealand Maritime Museum",
        "Christchurch Art Gallery Te Puna o Waiwhetū": "Christchurch Art Gallery",
        "Govett-Brewster Art Gallery and Len Lye Centre": "Govett-Brewster Art Gallery",
        "Museum of Transport and Technology": "MOTAT",
        "SEA LIFE Kelly Tarlton's Aquarium": "Kelly Tarlton's",
        "National Museum of the Royal New Zealand Navy": "Navy Museum",
        "Aviator Guy Menzies Replica Bi-Plane": "Guy Menzies Bi-Plane",
    ]

    /// The poster title for a place name. `keepTrackWord` keeps "Track" and its kin, for
    /// multi-day tracks whose name is the track's own ("Queen Charlotte Track").
    public static func shorten(_ name: String, keepTrackWord: Bool = false) -> String {
        if let known = knownShortNames[name] { return known }
        var title = tidy(name)
        if title.isEmpty { return name }
        if let dual = splitDual(title) {
            let strip = { (s: String) in keepTrackWord ? s : stripGeneric(s) }
            let whole = strip(dual.joined)
            if whole.count <= comfortableLength {
                title = whole
            } else {
                let halves = [strip(dual.first), strip(dual.second)]
                let featured = halves.first { hasFeatureWord($0) && $0.count <= comfortableLength + 4 }
                title = featured ?? halves[0]
            }
        } else if !keepTrackWord {
            title = stripGeneric(title)
        }
        if title.count > comfortableLength { title = dropTrailingAnd(title) }
        return title.isEmpty ? name : title
    }

    // MARK: Pieces

    /// Without a bracketed aside, a " - " tail or a comma tail, and with spaces tidied.
    static func tidy(_ name: String) -> String {
        var s = name
        if let open = s.firstIndex(of: "("), open != s.startIndex { s = String(s[..<open]) }
        for separator in [" - ", ", ", " – "] {
            if let range = s.range(of: separator), range.lowerBound != s.startIndex { s = String(s[..<range.lowerBound]) }
        }
        return s.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// The two halves of a dual name, each completed with the words the source put after the
    /// second half ("... Wairua Lighthouse Walk" gives "Te Rerenga Wairua Lighthouse Walk"),
    /// and the whole name with tidy slashes. Nil when the name is not a dual name.
    static func splitDual(_ name: String) -> (first: String, second: String, joined: String)? {
        let parts = name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1], parts[0] + " / " + parts[1])
    }

    /// Generic tails, longest first so "Loop Track" goes before "Track".
    static let genericTails: [String] = [
        "Scenic Reserve Walk", "Scenic Reserve", "Recreation Reserve", "Historic Reserve", "Nature Walk",
        "Loop Track", "Loop Walk", "Circuit Track", "Walking Track", "Nature Trail", "Walkway", "Walks",
        "Walking Tracks", "Tracks", "Track", "Walk", "Loop", "Car Park", "Carpark", "Trailhead",
    ]

    /// Words that name a feature on their own, so "Huka Falls" can lose "Track" and a half of
    /// a dual name with one in it is the recognisable half.
    static let featureWords: Set<String> = [
        "falls", "cape", "lake", "mount", "mt", "peak", "glacier", "boulders", "point", "beach", "bay", "gorge",
        "valley", "caves", "cave", "island", "head", "heads", "rocks", "spit", "lighthouse", "museum", "pools",
        "springs", "hill", "summit", "saddle", "pass", "river", "lagoon", "cove", "arch", "blowhole", "tarn",
        "tarns", "basin", "dome", "rapids", "forest", "gardens", "garden", "crater", "volcano", "ridge",
        "gallery", "house", "knob", "bridge", "rock",
    ]

    static func hasFeatureWord(_ s: String) -> Bool {
        s.lowercased().split { !$0.isLetter }.contains { featureWords.contains(String($0)) }
    }

    /// Without one generic tail, when what is left still names the place.
    static func stripGeneric(_ s: String) -> String {
        for tail in genericTails {
            guard s.count > tail.count + 1,
                  s.lowercased().hasSuffix(" " + tail.lowercased()) else { continue }
            let rest = String(s.dropLast(tail.count + 1)).trimmingCharacters(in: .whitespaces)
            let words = rest.split(separator: " ")
            let last = words.last.map { $0.lowercased() } ?? ""
            // Never leave a dangling connector: "Huka Falls to", "Lake of the".
            if ["to", "of", "the", "and", "via", "&"].contains(last) { return s }
            // What is left must still name the place: it ends in a feature ("Roys Peak"), is
            // a feature and a name ("Cape Foulwind"), or is a two-word name with no feature
            // in it ("Ben Lomond"). "Mt Ngongotahā Jubilee" names a track, not a place.
            let lowered = words.map { $0.lowercased() }
            let endsInFeature = featureWords.contains(last)
            let featureFirstPair = lowered.count == 2 && featureWords.contains(lowered[0])
            let noFeature = lowered.count >= 2 && !lowered.contains { featureWords.contains($0) }
            if endsInFeature || featureFirstPair || noFeature { return rest }
            return s
        }
        return s
    }
}

extension PosterNames {
    /// "Pancake Rocks and Blowholes" to "Pancake Rocks", "Ashburton Art Gallery & Heritage
    /// Centre" to "Ashburton Art Gallery": one or two last words after "and", and only when
    /// what is left ends in a feature.
    static func dropTrailingAnd(_ s: String) -> String {
        let words = s.split(separator: " ").map(String.init)
        guard words.count >= 4 else { return s }
        for tail in [1, 2] where words.count - tail - 1 >= 2 {
            let joiner = words[words.count - tail - 1].lowercased()
            guard joiner == "and" || joiner == "&" else { continue }
            let rest = words.dropLast(tail + 1)
            guard let last = rest.last?.lowercased(), featureWords.contains(last) else { return s }
            return rest.joined(separator: " ")
        }
        return s
    }
}

extension PosterNames {
    /// Camp words that may go when a camp's name is too long for a poster; the kind label
    /// under the title says what it is.
    static let campTails: [String] = [
        "Freedom Camping Area", "Freedom Camping", "Camping Ground", "Camping Area", "Camp Ground", "Campground",
        "Campsite", "Motor Camp", "Camp",
    ]

    /// A camp's poster title: "Hipapatua / Reid's Farm", "Queenstown Lakeview" (from
    /// "Hampshire Holiday Parks - Queenstown Lakeview"), "New Windsor" (from "Freedom camping,
    /// New Windsor"), the locality for a camp named only "Freedom camping".
    public static func campTitle(_ name: String, locality: String?) -> String {
        // A chain's name first, the park second: the park is the name.
        if let range = name.range(of: " - "), name[..<range.lowerBound].lowercased().hasSuffix("holiday parks") {
            let park = String(name[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !park.isEmpty { return park }
        }
        var title = tidy(name)
        if DayIdeas.isGenericName(title) {
            if let comma = name.range(of: ", ") {
                let place = String(name[comma.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !place.isEmpty { return place }
            }
            if let locality, !locality.isEmpty { return locality }
            return title
        }
        title = title.replacingOccurrences(of: "/", with: " / ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard title.count > comfortableLength else { return title }
        for tail in campTails where title.lowercased().hasSuffix(" " + tail.lowercased()) {
            let rest = String(title.dropLast(tail.count + 1)).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty, !DayIdeas.isGenericName(rest) { return rest }
        }
        return title
    }
}

public extension Place {
    /// The short name for a poster. See `PosterNames`. Multi-day tracks keep "Track"; camps
    /// follow `PosterNames.campTitle`.
    var posterTitle: String {
        kind == .camp
            ? PosterNames.campTitle(name, locality: locality)
            : PosterNames.shorten(name, keepTrackWord: isOvernightWalk)
    }
}

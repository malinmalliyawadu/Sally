import Foundation

/// Which places are never offered as a day out, whatever their score: places of mourning and
/// tragedy, which deserve better than a cheerful poster, and places that are not outings at
/// all (a rugby union's office, a school, a heritage marker that is only a city's name).
public extension Place {
    /// False for a place that should never be suggested as an outing:
    /// - a place of mourning or tragedy: cemeteries, graves, tombs, urupā and wāhi tapu,
    ///   disaster and crash sites (Pike River, Cave Creek, Erebus, Tangiwai), wrecks, battle
    ///   sites and memorials to the dead;
    /// - clubs, sports grounds and unions, offices, schools, asylums and prisons, unless the
    ///   place is a museum or gallery about them ("Rugby Museum", "School of Mines");
    /// - a sight whose name is only a region, district or city ("Mid Canterbury Rugby",
    ///   "Ōtautahi", "Wellington").
    ///
    /// The place still appears in search and on the map: this only keeps it off Today.
    var suitsADayOut: Bool {
        let text = DayOutRules.words(name)
        return !DayOutRules.isPlaceOfMourning(self, words: text) && !DayOutRules.isNotAnOuting(self, words: text)
    }

    /// True for a cemetery, grave, urupā, wāhi tapu, disaster or crash site, wreck, battle site
    /// or memorial to the dead. Decided from the name, the category and, for a sight, its
    /// summary.
    var isPlaceOfMourning: Bool {
        DayOutRules.isPlaceOfMourning(self, words: DayOutRules.words(name))
    }

    /// True for something that is not an outing: a club, a sports ground or union, an office, a
    /// school, a marae, or a sight named only for a region, district or city.
    var isNotAnOuting: Bool {
        DayOutRules.isNotAnOuting(self, words: DayOutRules.words(name))
    }
}

/// The word lists behind `Place.suitsADayOut`.
enum DayOutRules {
    static func isPlaceOfMourning(_ place: Place, words text: [String]) -> Bool {
        if !mourningWords.isDisjoint(with: text) { return true }
        for listed in tragedyRuns where containsRun(text, listed) { return true }
        let category = place.sight?.category
        let isMuseum = category.map(museumCategories.contains) ?? false
        // A sight's summary is a line about the thing itself; a walk's is about the walk, and
        // may mention a wāhi tapu only to ask walkers to respect it.
        let summary = place.kind == .sight ? words(place.sight?.summary ?? "") : []
        for phrase in mourningPhraseRuns where containsRun(text, phrase) || containsRun(summary, phrase) {
            // A museum may bear the name (Auckland War Memorial Museum).
            if isMuseum && phrase == ["war", "memorial"] { continue }
            return true
        }
        // Words that also turn up in an ordinary summary ("the wreck of a ship" in a beach's
        // story) count there only for a historic site, which is the wreck itself.
        if category == "Historic site", !summaryTragedyWords.isDisjoint(with: summary) { return true }
        // A memorial to the dead, never a museum that bears the name.
        if text.contains("memorial") || text.contains("cenotaph"), !isMuseum, place.kind != .walk { return true }
        // A ship's name alone on a historic site is its wreck ("SS Tararua", "MV Rena").
        if category == "Historic site", let first = text.first, shipPrefixes.contains(first), text.count <= 4 {
            return true
        }
        return false
    }

    static func isNotAnOuting(_ place: Place, words text: [String]) -> Bool {
        if place.sight?.category == "Marae" { return true }  // A marae is visited by invitation.
        guard place.kind == .sight || place.kind == .viewpoint else { return false }
        let isMuseum = place.sight?.category.map(museumCategories.contains) ?? false
        if !isMuseum, !notOutingWords.isDisjoint(with: text) { return true }
        return isOnlyDistrictName(text)
    }

    /// Folded, lowercased words of a name, split on anything that is not a letter or digit.
    static func words(_ s: String) -> [String] {
        // Most names are plain ASCII, where lowercasing is all the folding needed and is far
        // cheaper than Foundation's folding.
        let folded = s.utf8.allSatisfy { $0 < 0x80 } ? s.lowercased() : s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Named tragedies, as folded word runs.
    static let tragedies: [String] = [
        "pike river", "pike29", "cave creek", "erebus", "tangiwai", "brunner mine", "strongman mine",
        "flight 441", "empty chairs", "ballantynes", "wahine", "kaimai air",
    ]

    static let tragedyRuns = tragedies.map { $0.split(separator: " ").map(String.init) }
    static let mourningPhraseRuns = mourningPhrases.map { $0.split(separator: " ").map(String.init) }

    /// True when `run` appears in `words` as consecutive words.
    static func containsRun(_ words: [String], _ run: [String]) -> Bool {
        guard let first = run.first, words.count >= run.count else { return false }
        for i in 0...(words.count - run.count) where words[i] == first {
            if run.count == 1 || Array(words[(i + 1)..<(i + run.count)]) == Array(run.dropFirst()) { return true }
        }
        return false
    }

    static let mourningWords: Set<String> = [
        "cemetery", "cemeteries", "graveyard", "grave", "graves", "gravesite", "tomb", "tombs", "burial", "urupa",
        "crematorium", "mausoleum", "wreck", "wrecks", "shipwreck", "crash", "disaster", "massacre", "battlefield",
        "battle", "asylum", "psychiatric", "lazaret",
    ]

    static let mourningPhrases: [String] = [
        "wahi tapu", "prisoner of war", "war memorial", "air crash", "mine disaster", "earthquake memorial",
    ]

    /// Count in a historic site's summary: its story is the loss.
    static let summaryTragedyWords: Set<String> = [
        "wreck", "wrecked", "shipwreck", "sank", "crashed", "crash", "disaster", "killed", "massacre", "drowned",
        "urupa", "burial", "graves",
    ]

    static let shipPrefixes: Set<String> = ["ss", "mv", "ms", "hms", "hmnzs", "rms", "ps", "sv", "hmas"]

    static let museumCategories: Set<String> = ["Museum", "Gallery"]

    static let notOutingWords: Set<String> = [
        "club", "clubrooms", "rugby", "cricket", "bowls", "bowling", "netball", "hockey", "league", "racecourse",
        "raceway", "stadium", "office", "offices", "school", "college", "kindergarten", "council", "headquarters",
        "prison", "barracks", "turnstile", "grandstand",
    ]

    /// Regions, districts and the Māori names of cities, as folded word runs.
    static let districts: [String] = [
        "northland", "auckland", "tamaki makaurau", "waikato", "thames valley", "bay of plenty", "gisborne", "poverty bay",
        "east coast", "hawkes bay", "hawke s bay", "heretaunga", "taranaki", "manawatu", "whanganui", "wanganui",
        "horowhenua", "kapiti", "wairarapa", "wellington", "te whanganui a tara", "tasman", "nelson", "whakatu",
        "marlborough", "west coast", "buller", "canterbury", "christchurch", "otautahi", "o tautahi", "otago", "dunedin",
        "otepoti", "southland", "murihiku", "hamilton", "kirikiriroa", "poneke", "aotearoa", "new zealand",
    ]

    static let districtWords: Set<String> = Set(districts.flatMap { $0.split(separator: " ").map(String.init) })
    static let districtsLongestFirst = districts.sorted { $0.count > $1.count }

    /// Words that add nothing to a district's name.
    static let districtFillers: Set<String> = [
        "our", "city", "district", "region", "regional", "the", "of", "mid", "north", "south", "east", "west",
        "central", "upper", "lower", "greater", "rugby", "union", "club", "council", "bush", "o", "te", "a", "and",
        "wolves", "sub",
    ]

    /// True when a name, less its region and district names, is nothing but filler.
    static func isOnlyDistrictName(_ words: [String]) -> Bool {
        guard !words.isEmpty, words.allSatisfy({ districtFillers.contains($0) || districtWords.contains($0) }) else { return false }
        var rest = " " + words.joined(separator: " ") + " "
        var found = false
        for district in districtsLongestFirst {
            while let range = rest.range(of: " \(district) ") {
                rest.replaceSubrange(range, with: " ")
                found = true
            }
        }
        guard found else { return false }
        return rest.split(separator: " ").allSatisfy { districtFillers.contains(String($0)) }
    }
}

import SallyCore

// Words and SF Symbol names come from SallyCore (`Display.swift`, `Format.swift`), so the
// phone and CarPlay always say the same thing. This file only holds app-side presentation
// built on top of them.

nonisolated extension Essential {
    /// Header for the next few answers below the lead panel: "More gyms", "More camps".
    var moreTitle: String {
        "More \(primaryKind.pluralName.lowercased())"
    }

    /// Board and CarPlay legend when there is no answer in range.
    static let nothingNearby = "Nothing nearby"
}

nonisolated extension Place {
    /// SallyCore's `subtitleParts` without the parts the screen already says: anything the
    /// name contains ("PAK'nSAVE" under "PAK'nSAVE Taupō") or that `alsoShown` contains
    /// ("24 hours" next to an "Open 24 hours" plate). Nil when nothing is left.
    func quietSubtitle(alsoShown: [String] = []) -> String? {
        let said = ([name] + alsoShown).map { $0.lowercased() }
        let parts = subtitleParts.filter { part in
            let p = part.lowercased()
            return !said.contains { $0.contains(p) }
        }
        guard let first = parts.first else { return nil }
        // Sally's own words read on mid-line ("Freedom camping, free"); names and places,
        // which SallyCore also lists here, keep their capitals.
        let ownWords: Set<String> = [Fee.free.displayName, Fee.paid.displayName, Fee.unknown.displayName, "Members only"]
        return Phrase.list([first] + parts.dropFirst().map { ownWords.contains($0) ? Phrase.lowercasedLead($0) : $0 })
    }
}

nonisolated extension CampInfo {
    /// "free", "$15", "$5 per hour", "paid", "fee unknown": the cost after the camp's name in
    /// a list row. A nightly price is shown as its figure (SallyCore's `nightlyPrice`); any
    /// other charge as the source gives it, never cut to a figure that reads as a night.
    var costWord: String {
        if fee == .free { return Fee.free.displayName.lowercased() }
        if let nightlyPrice { return nightlyPrice }
        if let text = costText?.trimmingCharacters(in: .whitespaces), text.contains("$") { return text }
        return fee.displayName.lowercased()
    }
}

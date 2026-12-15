import Foundation

/// How Sally strings facts into one line, on the phone and in the car alike:
/// "Hot pools, free entry", "Sleep, 4.2 km, free". Only Sally's own words are lower-cased
/// mid-line; names never are.
///
/// Belongs in SallyCore's `Format` once that package is free to change.
nonisolated enum Phrase {
    static let separator = ", "

    /// Joins the parts that are there with commas. The line always starts with a capital
    /// ("About 3 km, Want to go", "Waterfall, 4.2 km"), whatever the first part was, so no
    /// caller can get that wrong. Later parts are passed as given: lower-case a generated
    /// fact first with `lowercasedLead` ("Hot pools, free entry"); names and addresses
    /// ("Wellington", "Want to go") keep their capitals.
    static func list(_ parts: [String?]) -> String {
        let line = parts.compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: separator)
        return capitalisedLead(line)
    }

    /// Upper-cases the first letter only: "about 3 km" becomes "About 3 km"; "eBay" style
    /// names are not Sally's to start a line with, so this does not try to guess them.
    static func capitalisedLead(_ text: String) -> String {
        guard let first = text.first, first.isLowercase else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// Lower-cases the first word when it is a capitalised ordinary word ("Open", "Free"),
    /// and leaves acronyms and mixed-case brands ("DOC", "PAK'nSAVE") alone.
    static func lowercasedLead(_ text: String) -> String {
        let firstWord = text.prefix { $0.isLetter }
        guard let first = firstWord.first, first.isUppercase,
              firstWord.dropFirst().allSatisfy(\.isLowercase) else { return text }
        return first.lowercased() + text.dropFirst()
    }
}

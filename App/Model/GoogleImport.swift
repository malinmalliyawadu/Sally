import Foundation
import Observation
import OSLog
import SallyCore

/// The Google Maps import, from picked files to pins in the store. The import screen
/// drives one of these; `-sallyImport` drives the same object at launch.
///
/// Flow: `read(_:)` parses off the main actor and lands on `.review` (or `.nothingFound`,
/// or `.failed` for an archive that cannot be opened); `commit()` saves the chosen lists in
/// one background write and lands on `.done`. Nothing is stored before `commit()`.
@Observable
final class GoogleImportSession {
    enum Phase {
        /// The explainer: how to export from Google Takeout.
        case start
        /// Parsing the picked files.
        case reading
        /// What was found, before anything is saved.
        case review(ImportReview)
        /// Files were read but none of them is a saved-places file.
        case nothingFound(ImportReview)
        /// The pick could not be read at all.
        case failed(ImportFailure)
        /// Writing pins.
        case saving(PinWriteProgress, total: Int)
        case done(ImportOutcome)

        /// For animating between phases without comparing their payloads.
        var step: Int {
            switch self {
            case .start: 0
            case .reading: 1
            case .review: 2
            case .nothingFound: 3
            case .failed: 4
            case .saving: 5
            case .done: 6
            }
        }
    }

    private(set) var phase: Phase = .start
    /// Lists switched on in the review. All on by default.
    var enabledLists: Set<String> = []

    private let store: UserStore
    private let model: AppModel
    private var task: Task<Void, Never>?
    private static let log = Logger(subsystem: "nz.malin.sally", category: "import")

    init(store: UserStore = .shared, model: AppModel = .shared) {
        self.store = store
        self.model = model
    }

    /// Reads what Malin picked. URLs from the Files picker are security scoped; access is
    /// held only while parsing.
    func read(_ urls: [URL], securityScoped: Bool = true) {
        guard !urls.isEmpty else { return }
        task?.cancel()
        phase = .reading
        let existing = Set(store.pins().flatMap(\.allKeys))
        task = Task {
            let access = urls.map { securityScoped && $0.startAccessingSecurityScopedResource() }
            let started = ContinuousClock.now
            let result = await Self.parse(urls, existingKeys: existing)
            for (url, granted) in zip(urls, access) where granted { url.stopAccessingSecurityScopedResource() }
            guard !Task.isCancelled else { return }
            let elapsed = ContinuousClock.now - started
            Self.log.notice("Parsed \(urls.count) item(s) in \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)")
            switch result {
            case .success(let review):
                enabledLists = Set(review.lists.map(\.id))
                phase = review.takeout.foundNoSavedPlaces ? .nothingFound(review) : .review(review)
            case .failure(let failure):
                phase = .failed(failure)
            }
        }
    }

    /// Saves the places in the enabled lists, in one write off the main actor.
    func commit() {
        guard case .review(let review) = phase else { return }
        let records = review.records(enabledLists: enabledLists)
        guard !records.isEmpty else { return }
        let counts = review.counts(enabledLists: enabledLists)
        phase = .saving(.matching(0), total: records.count)
        task = Task {
            let started = ContinuousClock.now
            let result = await store.importPins(records) { progress in
                Task { @MainActor in
                    guard case .saving(_, let total) = self.phase else { return }
                    self.phase = .saving(progress, total: total)
                }
            }
            let elapsed = ContinuousClock.now - started
            Self.log.notice("Saved \(records.count) pins (\(result.inserted) new, \(result.updated) updated) in \(elapsed.formatted(.units(allowed: [.milliseconds])), privacy: .public)")
            SavedArrival.markPending()
            PinRefiner.shared.wake()
            let keys = Set(records.map(\.key))
            let nearest = model.savedNearest(in: store, limit: 400).filter { hit in
                if case .pin(let key) = hit.item.source { return keys.contains(key) }
                return false
            }
            phase = .done(ImportOutcome(
                inserted: result.inserted, updated: result.updated, newZealand: counts.newZealand,
                elsewhere: counts.elsewhere, unplaced: counts.unplaced, nearest: Array(nearest.prefix(3)),
                refinable: records.filter { $0.initialRefineState == .pending }.count
            ))
        }
    }

    /// Back to the explainer, for another pick.
    func reset() {
        task?.cancel()
        phase = .start
    }

    // MARK: Parsing

    @concurrent
    private nonisolated static func parse(_ urls: [URL], existingKeys: Set<String>) async -> Result<ImportReview, ImportFailure> {
        // Open each zip first, only to say precisely what is wrong with one that will not
        // open. `importFiles` reads them again; opening reads only the directory.
        var broken: [(name: String, error: ZipError)] = []
        for url in urls where url.pathExtension.lowercased() == "zip" {
            do { _ = try ZipArchive(url: url) } catch { broken.append((url.lastPathComponent, error)) }
        }
        if !broken.isEmpty, broken.count == urls.count, let first = broken.first {
            return .failure(ImportFailure(fileName: first.name, error: first.error, fileCount: urls.count))
        }
        let takeout = GoogleTakeout.importFiles(at: urls)
        if Task.isCancelled { return .success(ImportReview(takeout: TakeoutImport(), existingKeys: [])) }
        // Everything picked was unreadable (a folder Sally may not open, a file that vanished).
        let unreadable = takeout.issues.filter { $0.reason == .fileUnreadable || $0.reason == .fileTooLarge }
        if takeout.foundNoSavedPlaces, takeout.files.allSatisfy({ $0.kind == .unreadable }), let issue = unreadable.first {
            let tooLarge = issue.reason == .fileTooLarge
            return .failure(ImportFailure(fileName: issue.file, kind: tooLarge ? .tooLarge : .unreadable(issue.detail), fileCount: urls.count))
        }
        return .success(ImportReview(takeout: takeout, existingKeys: existingKeys))
    }
}

/// What an import found, worked out once off the main actor, ready to show and to save.
nonisolated struct ImportReview: Sendable {
    struct List: Identifiable, Sendable {
        let id: String
        let name: String
        let kind: TakeoutList.Kind
        let count: Int
    }

    /// One plain-words line about what was skipped or needs a look.
    struct Note: Identifiable, Sendable, Hashable {
        let id: String
        let symbol: String
        let text: String
        /// Quiet lines are routine (files that are not saved places); others deserve a look.
        let isQuiet: Bool
    }

    struct Counts: Sendable, Equatable {
        var total = 0
        var newZealand = 0
        var elsewhere = 0
        var unplaced = 0
        var new = 0
        var updates = 0
    }

    let takeout: TakeoutImport
    let lists: [List]
    let notes: [Note]
    /// Per pin, in `takeout.pins` order.
    private let facts: [Fact]

    private struct Fact: Sendable {
        enum Region: Sendable { case newZealand, elsewhere, unplaced }
        let region: Region
        let isNew: Bool
        let listIDs: Set<String>
    }

    init(takeout: TakeoutImport, existingKeys: Set<String>) {
        self.takeout = takeout
        lists = takeout.lists.map { List(id: $0.id, name: $0.name, kind: $0.kind, count: $0.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let idByName = Dictionary(takeout.lists.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        facts = takeout.pins.map { pin in
            let region: Fact.Region = if let c = pin.coordinate {
                SavedScope.isInNewZealand(c) ? .newZealand : .elsewhere
            } else if pin.countryCode == "NZ" {
                .newZealand
            } else {
                .unplaced
            }
            let isNew = !pin.identityKeys.contains { existingKeys.contains($0) }
            return Fact(region: region, isNew: isNew, listIDs: Set(pin.listNames.compactMap { idByName[$0] }))
        }
        notes = Self.notes(for: takeout)
    }

    func counts(enabledLists: Set<String>) -> Counts {
        var counts = Counts()
        for fact in facts where !fact.listIDs.isDisjoint(with: enabledLists) {
            counts.total += 1
            switch fact.region {
            case .newZealand: counts.newZealand += 1
            case .elsewhere: counts.elsewhere += 1
            case .unplaced: counts.unplaced += 1
            }
            if fact.isNew { counts.new += 1 } else { counts.updates += 1 }
        }
        return counts
    }

    /// The pins in the enabled lists, each carrying only the enabled lists' names.
    func records(enabledLists: Set<String>) -> [PinRecord] {
        let enabledNames = Set(lists.filter { enabledLists.contains($0.id) }.map(\.name))
        return zip(takeout.pins, facts).compactMap { pin, fact in
            guard !fact.listIDs.isDisjoint(with: enabledLists) else { return nil }
            return Self.record(for: pin, lists: pin.listNames.filter { enabledNames.contains($0) })
        }
    }

    static func record(for pin: ImportedPin, lists: [String]) -> PinRecord {
        let source: PinSource = if lists.contains(GoogleTakeout.starredListName) {
            .googleStarred
        } else if lists.contains(GoogleTakeout.labelledListName) {
            .googleLabeled
        } else {
            .googleSavedList
        }
        var record = PinRecord(
            key: pin.stableKey, name: pin.title, coordinate: pin.coordinate, address: pin.address, note: pin.note,
            listNames: lists, googleURL: pin.googleURL, source: source,
            accuracy: pin.coordinateSource == .exact ? .exact : .approximate
        )
        record.tags = pin.tags
        record.comment = pin.comment
        record.aliasKeys = Array(pin.identityKeys.dropFirst())
        record.countryCode = pin.countryCode
        record.geocodeQuery = pin.geocodeQuery
        return record
    }

    // MARK: Notes

    private static func notes(for takeout: TakeoutImport) -> [Note] {
        var notes: [Note] = []
        let byReason = Dictionary(grouping: takeout.issues, by: \.reason)
        func count(_ reason: TakeoutIssue.Reason) -> Int { byReason[reason]?.count ?? 0 }
        func files(_ reason: TakeoutIssue.Reason) -> [String] {
            var seen: [String] = []
            for issue in byReason[reason] ?? [] where !seen.contains(issue.file) { seen.append(issue.file) }
            return seen.map { ($0 as NSString).lastPathComponent }
        }

        for name in files(.fileUnreadable).prefix(3) {
            let detail = byReason[.fileUnreadable]?.first { ($0.file as NSString).lastPathComponent == name }?.detail
            notes.append(Note(id: "unreadable:\(name)", symbol: "exclamationmark.triangle",
                              text: "\(name) could not be read\(detail.map { ": \($0.lowercasedFirstWord)" } ?? "").", isQuiet: false))
        }
        if files(.fileUnreadable).count > 3 {
            notes.append(Note(id: "unreadable:more", symbol: "exclamationmark.triangle",
                              text: "\(files(.fileUnreadable).count - 3) more files could not be read.", isQuiet: false))
        }
        for name in files(.fileTooLarge).prefix(3) {
            notes.append(Note(id: "large:\(name)", symbol: "exclamationmark.triangle",
                              text: "\(name) is too large to be a saved places file, so it was not read.", isQuiet: false))
        }
        let locate = count(.cannotLocate)
        if locate > 0 {
            notes.append(Note(id: "locate", symbol: "mappin.slash",
                              text: "\(plural(locate, "place has", "places have")) only a link, with no name or position. \(locate == 1 ? "It comes" : "They come") in unplaced; open \(locate == 1 ? "it" : "them") in Google Maps from Saved.", isQuiet: false))
        }
        let rows = count(.rowWithoutPlace)
        if rows > 0 {
            notes.append(Note(id: "rows", symbol: "minus.circle",
                              text: "\(plural(rows, "row", "rows")) with no place in \(rows == 1 ? "it" : "them") skipped.", isQuiet: false))
        }
        for name in files(.unterminatedQuote) {
            notes.append(Note(id: "quote:\(name)", symbol: "exclamationmark.triangle",
                              text: "\(name) ends mid-row, so its last place may be incomplete.", isQuiet: false))
        }
        for name in files(.unexpectedEncoding) {
            notes.append(Note(id: "encoding:\(name)", symbol: "textformat",
                              text: "\(name) is not in UTF-8. Some accented letters may be wrong.", isQuiet: false))
        }
        let invalid = count(.invalidCoordinates)
        if invalid > 0 {
            notes.append(Note(id: "invalid", symbol: "location.slash",
                              text: "\(plural(invalid, "position", "positions")) out of range ignored. Those places come in by name.", isQuiet: false))
        }
        let duplicates = count(.duplicateInList)
        if duplicates > 0 {
            notes.append(Note(id: "duplicates", symbol: "square.on.square",
                              text: "\(plural(duplicates, "place", "places")) listed twice in one list, kept once.", isQuiet: true))
        }
        let other = count(.fileNotRecognised)
        if other > 0 {
            notes.append(Note(id: "other", symbol: "doc",
                              text: "\(plural(other, "other Google Maps file", "other Google Maps files")) ignored: reviews, settings and the like.", isQuiet: true))
        }
        return notes
    }

    /// "1 place has", "12 places have".
    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        n == 1 ? "1 \(one)" : "\(n.formatted()) \(many)"
    }

    /// Which Takeout product the export probably missed, when it holds no saved places.
    var missingProductAdvice: String {
        let paths = takeout.files.map(\.path) + takeout.issues.map(\.file)
        let hasMaps = paths.contains { $0.contains("Maps/") || $0.contains("Maps (") }
        if takeout.files.isEmpty && takeout.issues.isEmpty {
            return "Nothing in what you chose is a Google Maps file. Choose the Takeout zip, or its unzipped folder."
        }
        if hasMaps {
            return "This export has Google Maps settings and reviews, but not your lists. In Takeout, tick Saved for your lists and Maps (your places) for starred places, then export again."
        }
        return "None of these files is a Google Maps list. In Takeout, tick Saved for your lists and Maps (your places) for starred places, then choose the new export here."
    }
}

/// Why a pick could not be read at all, in words that say what to do next.
nonisolated struct ImportFailure: Sendable, Error {
    enum Kind: Sendable {
        case zip(ZipError)
        case tooLarge
        case unreadable(String?)
    }

    let fileName: String
    let kind: Kind
    let fileCount: Int

    init(fileName: String, error: ZipError, fileCount: Int) {
        self.fileName = fileName
        kind = .zip(error)
        self.fileCount = fileCount
    }

    init(fileName: String, kind: Kind, fileCount: Int) {
        self.fileName = fileName
        self.kind = kind
        self.fileCount = fileCount
    }

    var title: String {
        switch kind {
        case .zip(.tooManyEntries), .zip(.centralDirectoryTooLarge), .zip(.entryTooLarge), .tooLarge:
            "This export is too big"
        case .zip(.notAZipArchive):
            "That is not a zip Sally can open"
        case .zip(.truncated):
            "The download is incomplete"
        case .zip(.encryptedEntry):
            "The zip is password protected"
        default:
            "Sally could not read that"
        }
    }

    var message: String {
        switch kind {
        case .zip(.tooManyEntries), .zip(.centralDirectoryTooLarge), .zip(.entryTooLarge), .tooLarge:
            "\(fileName) holds far more than saved places, probably a whole Google account. In Takeout, choose Deselect all, tick only Saved and Maps (your places), and export again."
        case .zip(.notAZipArchive):
            "\(fileName) does not look like a Takeout zip. If its download stopped early, download it again from the Takeout email, then choose it here."
        case .zip(.truncated), .zip(.corrupt), .zip(.sizeMismatch), .zip(.checksumMismatch):
            "\(fileName) is cut short or damaged, which usually means the download stopped early. Download it again from the Takeout email."
        case .zip(.multiDiskArchive), .zip(.unsupportedCompression):
            "\(fileName) is packed in a way Sally does not read. Open it in Files to unzip it, then choose the folder here."
        case .zip(.encryptedEntry):
            "Takeout zips are not usually locked. Unzip \(fileName) in Files, then choose the folder here."
        case .zip(.unreadable(let reason)), .unreadable(let reason?):
            "\(reason). If the file is in iCloud Drive, open it in Files once so it downloads, then choose it again."
        case .unreadable(nil):
            "If the file is in iCloud Drive, open it in Files once so it downloads, then choose it again."
        }
    }
}

/// What a finished import did.
nonisolated struct ImportOutcome: Sendable {
    let inserted: Int
    let updated: Int
    let newZealand: Int
    let elsewhere: Int
    let unplaced: Int
    /// The nearest imported places from the origin, nearest first.
    let nearest: [SavedItemHit]
    /// How many the refiner will try to pinpoint.
    let refinable: Int

    var total: Int { inserted + updated }
}

/// The Saved tab's arrival moment plays once after an import.
enum SavedArrival {
    private static let key = "saved.arrivalPending"

    static func markPending() { UserDefaults.standard.set(true, forKey: key) }

    /// True once after an import (or with `-sallyArrival`), then false.
    static func consume() -> Bool {
        if LaunchOptions.current.replayArrival, !replayed {
            replayed = true
            return true
        }
        guard UserDefaults.standard.bool(forKey: key) else { return false }
        UserDefaults.standard.set(false, forKey: key)
        return true
    }

    private static var replayed = false
}

nonisolated private extension String {
    /// "The archive is incomplete" to "the archive is incomplete".
    var lowercasedFirstWord: String { prefix(1).lowercased() + dropFirst() }
}

import Foundation

// Google Takeout saved places: the parsing layer behind Sally's one import screen.
//
// Formats, as checked against real exports on 2026-12-15 (see CLAUDE.md, "Saved places"):
//   - "Saved" product: `Saved/<List>.csv`, one file per list. UTF-8, LF, header
//     `Title,Note,URL,Tags,Comment`, then a row with no title or link that carries the list's
//     own tags and comment (all empty when it has none), then the places. Unnamed lists
//     are "Default list", and Google suffixes repeated file names "(1)", "(2)". Tags are
//     semicolon separated with stray spaces. Google's schema adds an optional collection
//     description line and blank line before the header; both are tolerated.
//   - "Maps (your places)" product: `Saved Places.json`, a GeoJSON FeatureCollection of
//     starred places. Properties `date`, `google_maps_url`, and either `location {name,
//     address, country_code?}` with real coordinates, or `[0, 0]` coordinates with a
//     boilerplate `Comment`. Older exports used `Title`, `Google Maps URL`, `Published`,
//     `Updated` and `Location {Business Name, Address, Country Code, Geo Coordinates}`.
//   - "Maps" product: `My labeled places/Labeled places.json`, GeoJSON with `name` and
//     `address` directly in properties and no URL or date.
// Files are told apart by content, never by path, because folder and file names are
// localised and have changed over the years. Everything else in a Takeout (reviews,
// followed places, commute settings, photos) is recognised as not a saved place.

/// One saved place read from a Takeout export.
public struct ImportedPin: Codable, Hashable, Sendable {
    /// How far to trust `coordinate`.
    public enum CoordinateSource: String, Codable, Hashable, Sendable {
        /// From the export's own coordinates or stated outright in the Google Maps link.
        case exact
        /// Decoded offline from the link's feature id (or, rarely, its map centre). Typically
        /// about 100 m out and sometimes 2 to 3 km: fine for "near me" ranking and to bias a
        /// search, never for a stated distance or for directions.
        case approximate
    }

    /// The place's name. Empty for a dropped pin or a place Google no longer names: check
    /// `needsName`.
    public var title: String
    public var note: String?
    public var comment: String?
    public var tags: [String]
    /// Every list this place is saved in, in import order, for example ["Starred places",
    /// "Want to go"]. Never empty.
    public var listNames: [String]
    /// The Google Maps link exactly as exported. Use it, or a search for `title`, for
    /// directions while `coordinateSource` is not `.exact`.
    public var googleURL: String?
    /// `0x<hex>:0x<hex>`, lowercase, when the link carries one.
    public var googleFeatureID: String?
    /// Google's decimal place id, from `cid=` or the second half of the feature id. The most
    /// stable key there is.
    public var googleCID: String?
    /// A Places API id ("ChIJ..."), rarely present.
    public var googlePlaceID: String?
    /// Nil when nothing gave a usable position. Never 0,0 or out of range.
    public var coordinate: Coordinate?
    /// Nil exactly when `coordinate` is nil.
    public var coordinateSource: CoordinateSource?
    public var address: String?
    /// ISO 3166-1 alpha-2, uppercase.
    public var countryCode: String?
    /// When Google says the place was saved or last changed.
    public var savedAt: Date?

    public init(
        title: String, note: String? = nil, comment: String? = nil, tags: [String] = [], listNames: [String],
        googleURL: String? = nil, googleFeatureID: String? = nil, googleCID: String? = nil,
        googlePlaceID: String? = nil, coordinate: Coordinate? = nil, coordinateSource: CoordinateSource? = nil,
        address: String? = nil, countryCode: String? = nil, savedAt: Date? = nil
    ) {
        self.title = title
        self.note = note
        self.comment = comment
        self.tags = tags
        self.listNames = listNames
        self.googleURL = googleURL
        self.googleFeatureID = googleFeatureID
        self.googleCID = googleCID
        self.googlePlaceID = googlePlaceID
        self.coordinate = coordinate
        self.coordinateSource = coordinate == nil ? nil : coordinateSource
        self.address = address
        self.countryCode = countryCode
        self.savedAt = savedAt
    }

    /// Every key this place can be recognised by, strongest first: `cid:` and `place:`
    /// (Google ids); failing those `url:` (the normalised link); failing that `name:` (folded
    /// title plus position rounded to about 100 m). Two pins with any key in common are the
    /// same place. The link is not a key when an id exists, because two different places
    /// can share a name and so a `/maps/place/<name>` link.
    public var identityKeys: [String] {
        var keys: [String] = []
        if let googleCID { keys.append("cid:\(googleCID)") }
        if let googlePlaceID { keys.append("place:\(googlePlaceID)") }
        if keys.isEmpty, let url = googleURL.map(GoogleMapsURL.init), let key = url.normalisedKey {
            keys.append("url:\(key)")
        }
        if keys.isEmpty {
            let name = TakeoutText.folded(title)
            let position = coordinate.map { String(format: "%.3f,%.3f", $0.lat, $0.lon) } ?? "-"
            keys.append("name:\(name)@\(position)")
        }
        return keys
    }

    /// The key to store and de-duplicate re-imports on: the first of `identityKeys`.
    public var stableKey: String { identityKeys[0] }

    /// No position from any source: only a geocoder can place it, using `geocodeQuery`.
    public var needsGeocoding: Bool { coordinate == nil }

    /// Has an approximate position and a name or address to search for: when there is
    /// signal, search `geocodeQuery` near `coordinate` and upgrade the pin to exact.
    public var canRefine: Bool { coordinateSource == .approximate && geocodeQuery != nil }

    /// Has no name: show it by position until a reverse geocode names it.
    public var needsName: Bool { title.isEmpty }

    /// Text for a geocoder: the title, plus the address when it adds anything. Nil when
    /// there is nothing to search for.
    public var geocodeQuery: String? {
        var parts: [String] = []
        let name = TakeoutText.singleLine(title)
        if !name.isEmpty, !Self.looksLikeLink(name), GoogleMapsURL.coordinatePair(name) == nil { parts.append(name) }
        if let address = address.map(TakeoutText.singleLine), !address.isEmpty {
            let foldedAddress = TakeoutText.folded(address)
            let foldedName = TakeoutText.folded(name)
            if parts.isEmpty || !(foldedAddress.contains(foldedName) || foldedName.contains(foldedAddress)) {
                parts.append(address)
            } else if foldedAddress.count > foldedName.count {
                parts = [address]
            }
        }
        let query = parts.joined(separator: ", ")
        return query.isEmpty ? nil : query
    }

    private static func looksLikeLink(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.")
    }
}

/// One list in an import, with how many places it holds after de-duplication.
public struct TakeoutList: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case starred
        case savedList
        case labelled
    }

    /// Stable within an export: "starred", "labelled", or the CSV file name without its
    /// extension (for example "Default list(1)").
    public var id: String
    /// What to show. "Default list" becomes `GoogleTakeout.unnamedListName`; a Google
    /// "(1)" file suffix becomes " 2", "(2)" becomes " 3", so every list keeps its own name.
    public var name: String
    public var kind: Kind
    public var count: Int
    /// The list's own description, note, tags and comment, when Google exported them (saved
    /// lists only: a description line before the header, and a first row with no title or
    /// link that carries the list's tags and comment).
    public var description: String?
    public var tags: [String]
    public var comment: String?

    public init(
        id: String, name: String, kind: Kind, count: Int, description: String? = nil, tags: [String] = [],
        comment: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.count = count
        self.description = description
        self.tags = tags
        self.comment = comment
    }
}

/// A file looked at during an import and what it turned out to be.
public struct TakeoutFile: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case savedList
        case starredPlaces
        case labelledPlaces
        /// Read but not a saved-places file. See the matching issue for what it looked like.
        case notSavedPlaces
        case unreadable
    }

    /// Path inside the archive, or the file name for a loose file.
    public var path: String
    public var kind: Kind
    /// The list the file feeds, when it is one.
    public var listName: String?
    /// Places read from it, before merging duplicates.
    public var placeCount: Int
}

/// Something the person should be able to see: a row skipped, a file not used.
public struct TakeoutIssue: Codable, Hashable, Sendable {
    public enum Reason: String, Codable, Hashable, Sendable {
        /// A CSV or JSON file that is not a saved-places file (reviews, followed places ...).
        case fileNotRecognised
        /// A file that could not be read or parsed at all.
        case fileUnreadable
        /// Over the size limit, so not read.
        case fileTooLarge
        /// A row or feature with content but no name, link or position. Skipped.
        case rowWithoutPlace
        /// Imported, but with no position, name or address to find it by: the person must
        /// open `googleURL` or fix it by hand.
        case cannotLocate
        /// The same place twice in one list. Merged into one pin.
        case duplicateInList
        /// Coordinates outside the valid range were ignored.
        case invalidCoordinates
        /// The file ended inside a quoted field; the last row may be incomplete.
        case unterminatedQuote
        /// Not valid UTF-8, read as Windows-1252. Accented letters may be wrong.
        case unexpectedEncoding
    }

    public var file: String
    /// CSV: the 1-based line the row starts on. GeoJSON: the 1-based feature number.
    public var row: Int?
    public var reason: Reason
    /// Extra context in plain English, for example "Google Maps reviews" or the place title.
    public var detail: String?

    public init(file: String, row: Int? = nil, reason: Reason, detail: String? = nil) {
        self.file = file
        self.row = row
        self.reason = reason
        self.detail = detail
    }
}

/// Everything one import produced. Nothing is dropped without a matching issue.
public struct TakeoutImport: Hashable, Sendable {
    /// De-duplicated across lists and files, ordered by list (starred, saved lists by name,
    /// labelled) and then by position in the export.
    public var pins: [ImportedPin]
    public var lists: [TakeoutList]
    public var files: [TakeoutFile]
    public var issues: [TakeoutIssue]
    /// Files that were not even candidates (images, HTML, macOS metadata), not listed.
    public var ignoredFileCount: Int

    public init(
        pins: [ImportedPin] = [], lists: [TakeoutList] = [], files: [TakeoutFile] = [],
        issues: [TakeoutIssue] = [], ignoredFileCount: Int = 0
    ) {
        self.pins = pins
        self.lists = lists
        self.files = files
        self.issues = issues
        self.ignoredFileCount = ignoredFileCount
    }

    /// True when no saved-places file was found at all, as opposed to empty lists.
    public var foundNoSavedPlaces: Bool {
        !files.contains { [.savedList, .starredPlaces, .labelledPlaces].contains($0.kind) }
    }
}

public enum TakeoutError: Error, Hashable, Sendable {
    /// The archive itself could not be opened.
    case archive(ZipError)
}

/// Entry points for importing Google Takeout files. All are synchronous and pure: call them
/// off the main actor for big exports.
public enum GoogleTakeout {
    /// List name for starred places from `Saved Places.json`.
    public static let starredListName = "Starred places"
    /// List name for home, work and other labels from `Labeled places.json`.
    public static let labelledListName = "Labelled places"
    /// What Google's "Default list" (a list saved without a name) is called in Sally. Not
    /// "Saved", which is the name of Sally's own collection.
    public static let unnamedListName = "Unnamed list"

    /// Imports a Takeout zip on disk. Reads only the CSV and JSON entries, one at a time.
    public static func importArchive(at url: URL, limits: ZipArchive.Limits = .default) throws(TakeoutError) -> TakeoutImport {
        let archive: ZipArchive
        do { archive = try ZipArchive(url: url, limits: limits) } catch { throw .archive(error) }
        var importer = TakeoutImporter(limits: limits)
        importer.add(archive: archive, prefix: "", depth: 0)
        return importer.finish()
    }

    /// Imports a Takeout zip held in memory.
    public static func importArchive(data: Data, limits: ZipArchive.Limits = .default) throws(TakeoutError) -> TakeoutImport {
        let archive: ZipArchive
        do { archive = try ZipArchive(data: data, limits: limits) } catch { throw .archive(error) }
        var importer = TakeoutImporter(limits: limits)
        importer.add(archive: archive, prefix: "", depth: 0)
        return importer.finish()
    }

    /// Imports one saved-list CSV. The file name (for example "Want to go.csv") names the list.
    public static func importList(csv data: Data, fileName: String) -> TakeoutImport {
        var importer = TakeoutImporter(limits: .default)
        importer.add(data: data, path: fileName, forcing: .csv)
        return importer.finish()
    }

    /// Imports one GeoJSON file: `Saved Places.json` or `Labeled places.json`, told apart by content.
    public static func importPlaces(geoJSON data: Data, fileName: String) -> TakeoutImport {
        var importer = TakeoutImporter(limits: .default)
        importer.add(data: data, path: fileName, forcing: .json)
        return importer.finish()
    }

    /// Imports one file of any supported kind (CSV, GeoJSON or zip), sniffed by content.
    public static func importFile(_ data: Data, fileName: String) -> TakeoutImport {
        var importer = TakeoutImporter(limits: .default)
        importer.add(data: data, path: fileName, forcing: nil)
        return importer.finish()
    }

    /// Imports whatever the person picked: zips (all parts of a split Takeout), loose CSV and
    /// GeoJSON files, and folders (an unzipped Takeout), merged into one result. Never throws:
    /// a file that cannot be read becomes an issue. Security-scoped access is the caller's job.
    public static func importFiles(at urls: [URL], limits: ZipArchive.Limits = .default) -> TakeoutImport {
        var importer = TakeoutImporter(limits: limits)
        for url in urls { importer.add(url: url) }
        return importer.finish()
    }

    /// De-duplicates pins that share any identity key, keeping every list name, note and tag.
    /// Use it to fold a fresh import into pins already stored, or several imports together.
    public static func merged(_ pins: [ImportedPin]) -> [ImportedPin] {
        PinMerger.merge(pins.map { PinDraft(pin: $0) }).pins
    }
}

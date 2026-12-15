import Foundation

/// Where a draft pin came from, for issues.
struct PinOrigin: Hashable, Sendable {
    var file: String
    var row: Int?
}

/// A pin plus how much to trust its title and coordinate, used while merging.
struct PinDraft: Sendable {
    var pin: ImportedPin
    /// 2: a real name (Title column, location name). 1: read from the link. 0: none.
    var titleRank: Int
    /// 4: export geometry. 3: stated in the link. 2: decoded from the feature id. 0: none.
    var coordinateRank: Int
    var origin: PinOrigin?

    init(pin: ImportedPin, titleRank: Int? = nil, coordinateRank: Int? = nil, origin: PinOrigin? = nil) {
        self.pin = pin
        self.titleRank = titleRank ?? (pin.title.isEmpty ? 0 : 2)
        self.coordinateRank = coordinateRank ?? {
            switch pin.coordinateSource {
            case .exact: 3
            case .approximate: 2
            case nil: 0
            }
        }()
        self.origin = origin
    }
}

enum PinMerger {
    struct Result {
        var pins: [ImportedPin]
        /// The first origin of each merged pin, parallel to `pins`.
        var origins: [PinOrigin?]
        /// Drafts that repeated a place already in the same list.
        var duplicates: [(origin: PinOrigin?, title: String)]
    }

    /// Groups drafts that share any identity key (union-find), keeping first-seen order.
    static func merge(_ drafts: [PinDraft]) -> Result {
        var parent = Array(drafts.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        var owner: [String: Int] = [:]
        for (index, draft) in drafts.enumerated() {
            for key in draft.pin.identityKeys {
                if let other = owner[key] {
                    let a = root(other), b = root(index)
                    if a != b { parent[max(a, b)] = min(a, b) }
                } else {
                    owner[key] = index
                }
            }
        }

        var groups: [Int: [Int]] = [:]
        var order: [Int] = []
        for index in drafts.indices {
            let r = root(index)
            if groups[r] == nil { order.append(r) }
            groups[r, default: []].append(index)
        }

        var result = Result(pins: [], origins: [], duplicates: [])
        result.pins.reserveCapacity(order.count)
        for r in order {
            guard let members = groups[r] else { continue }
            var merged = drafts[members[0]]
            for index in members.dropFirst() {
                let next = drafts[index]
                if next.pin.listNames.contains(where: merged.pin.listNames.contains) {
                    result.duplicates.append((next.origin, next.pin.title))
                }
                fold(next, into: &merged)
            }
            result.pins.append(merged.pin)
            result.origins.append(merged.origin)
        }
        return result
    }

    private static func fold(_ next: PinDraft, into merged: inout PinDraft) {
        var pin = merged.pin
        let other = next.pin
        if next.titleRank > merged.titleRank {
            pin.title = other.title
            merged.titleRank = next.titleRank
        }
        if next.coordinateRank > merged.coordinateRank {
            pin.coordinate = other.coordinate
            pin.coordinateSource = other.coordinateSource
            merged.coordinateRank = next.coordinateRank
        }
        for name in other.listNames where !pin.listNames.contains(name) { pin.listNames.append(name) }
        pin.note = joinDistinct(pin.note, other.note)
        pin.comment = joinDistinct(pin.comment, other.comment)
        for tag in other.tags where !pin.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            pin.tags.append(tag)
        }
        pin.googleURL = pin.googleURL ?? other.googleURL
        pin.googleFeatureID = pin.googleFeatureID ?? other.googleFeatureID
        pin.googleCID = pin.googleCID ?? other.googleCID
        pin.googlePlaceID = pin.googlePlaceID ?? other.googlePlaceID
        pin.address = pin.address ?? other.address
        pin.countryCode = pin.countryCode ?? other.countryCode
        switch (pin.savedAt, other.savedAt) {
        case let (a?, b?): pin.savedAt = min(a, b)
        case (nil, let b): pin.savedAt = b
        default: break
        }
        merged.pin = pin
    }

    private static func joinDistinct(_ a: String?, _ b: String?) -> String? {
        guard let b, !b.isEmpty else { return a }
        guard let a, !a.isEmpty else { return b }
        if a == b || a.contains(b) { return a }
        return a + "\n\n" + b
    }
}

/// Collects files, recognises them by content, and turns them into one `TakeoutImport`.
struct TakeoutImporter {
    enum Format { case csv, json, zip }

    private struct FileResult {
        var path: String
        var listID: String
        var listName: String
        var listKind: TakeoutList.Kind
        var drafts: [PinDraft]
        var metadata = ListMetadata()
    }

    struct ListMetadata {
        var description: String?
        var tags: [String] = []
        var comment: String?
    }

    let limits: ZipArchive.Limits
    private var results: [FileResult] = []
    private var files: [TakeoutFile] = []
    private var issues: [TakeoutIssue] = []
    private var ignored = 0

    init(limits: ZipArchive.Limits) {
        self.limits = limits
    }

    // MARK: - Inputs

    mutating func add(url: URL) {
        let path = url.lastPathComponent
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            issues.append(TakeoutIssue(file: path, reason: .fileUnreadable, detail: "The file is missing"))
            files.append(TakeoutFile(path: path, kind: .unreadable, placeCount: 0))
            return
        }
        if isDirectory.boolValue {
            addFolder(url)
        } else {
            addFile(url, path: path)
        }
    }

    private mutating func addFolder(_ folder: URL) {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            issues.append(TakeoutIssue(file: folder.lastPathComponent, reason: .fileUnreadable, detail: "The folder could not be read"))
            return
        }
        let base = folder.standardizedFileURL.pathComponents
        var found: [(URL, String)] = []
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: Set(keys)))?.isRegularFile == true else { continue }
            let components = url.standardizedFileURL.pathComponents
            let relative = ([folder.lastPathComponent] + components.dropFirst(base.count)).joined(separator: "/")
            found.append((url, relative))
        }
        // The enumerator's order is the file system's; sort so results never depend on it.
        for (url, relative) in found.sorted(by: { $0.1 < $1.1 }) { addFile(url, path: relative) }
    }

    private mutating func addFile(_ url: URL, path: String) {
        if Self.isJunk(path) { ignored += 1; return }
        guard let format = Self.format(forExtension: url.pathExtension) else { ignored += 1; return }
        if format == .zip {
            do {
                let archive = try ZipArchive(url: url, limits: limits)
                add(archive: archive, prefix: path + "/", depth: 0)
            } catch {
                unreadable(path, Self.describe(error))
            }
            return
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard UInt64(max(0, size)) <= limits.maxEntrySize else {
            issues.append(TakeoutIssue(file: path, reason: .fileTooLarge, detail: "\(size) bytes"))
            return
        }
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            add(data: data, path: path, forcing: format)
        } catch {
            unreadable(path, error.localizedDescription)
        }
    }

    mutating func add(archive: ZipArchive, prefix: String, depth: Int) {
        for entry in archive.entries {
            let path = prefix + entry.name
            if Self.isJunk(entry.name) { ignored += 1; continue }
            guard let format = Self.format(forExtension: (entry.fileName as NSString).pathExtension),
                  format != .zip || depth == 0
            else { ignored += 1; continue }
            guard entry.uncompressedSize <= limits.maxEntrySize else {
                issues.append(TakeoutIssue(file: path, reason: .fileTooLarge, detail: "\(entry.uncompressedSize) bytes"))
                continue
            }
            let data: Data
            do { data = try archive.data(for: entry) } catch {
                unreadable(path, Self.describe(error))
                continue
            }
            if format == .zip {
                do {
                    let inner = try ZipArchive(data: data, limits: limits)
                    add(archive: inner, prefix: path + "/", depth: depth + 1)
                } catch {
                    unreadable(path, Self.describe(error))
                }
            } else {
                add(data: data, path: path, forcing: format)
            }
        }
    }

    mutating func add(data: Data, path: String, forcing: Format?) {
        let format = forcing ?? Self.format(forExtension: (path as NSString).pathExtension) ?? Self.sniff(data)
        switch format {
        case .csv: addCSV(data, path: path)
        case .json: addJSON(data, path: path)
        case .zip:
            do {
                let archive = try ZipArchive(data: data, limits: limits)
                add(archive: archive, prefix: path + "/", depth: 0)
            } catch {
                unreadable(path, Self.describe(error))
            }
        }
    }

    // MARK: - CSV saved lists

    private enum Column: CaseIterable { case title, note, url, tags, comment }

    private mutating func addCSV(_ data: Data, path: String) {
        let document = CSV.parse(data)
        if document.usedFallbackEncoding { issues.append(TakeoutIssue(file: path, reason: .unexpectedEncoding)) }

        guard let (columns, firstRow) = Self.locateColumns(document.records) else {
            notRecognised(path, "A spreadsheet without Title and URL columns")
            return
        }
        if document.hadUnterminatedQuote { issues.append(TakeoutIssue(file: path, reason: .unterminatedQuote)) }

        let stem = Self.stem(path)
        let listName = Self.listName(forStem: stem)
        var drafts: [PinDraft] = []
        var metadata = ListMetadata()
        // Google's schema puts an optional collection description before the header.
        let headerIndex = firstRow - 1
        let preamble = document.records[..<max(0, headerIndex)].filter { !$0.isBlank }
            .map { $0.fields.filter { !$0.isEmpty }.joined(separator: ", ") }
        if !preamble.isEmpty { metadata.description = TakeoutText.multiLine(preamble.joined(separator: "\n")) }

        for (offset, record) in document.records[firstRow...].enumerated() where !record.isBlank {
            func field(_ column: Column) -> String {
                guard let index = columns[column], index < record.fields.count else { return "" }
                return record.fields[index]
            }
            // The first row after the header belongs to the list itself when it has no title
            // and no link: its tags, note and comment describe the collection (checked against
            // a real export, where it carried the list's tag).
            if offset == 0, TakeoutText.singleLine(field(.title)).isEmpty,
               field(.url).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                metadata.tags = field(.tags).split(separator: ";").map { TakeoutText.singleLine(String($0)) }.filter { !$0.isEmpty }
                metadata.comment = TakeoutText.multiLine(field(.comment))
                if let note = TakeoutText.multiLine(field(.note)) {
                    metadata.description = [metadata.description, note].compactMap { $0 }.joined(separator: "\n\n")
                }
                continue
            }
            let origin = PinOrigin(file: path, row: record.line)
            var title = TakeoutText.singleLine(field(.title))
            let rawURL = field(.url).trimmingCharacters(in: .whitespacesAndNewlines)
            let note = TakeoutText.multiLine(field(.note))
            let comment = TakeoutText.multiLine(field(.comment))
            let tags = field(.tags).split(separator: ";").map { TakeoutText.singleLine(String($0)) }.filter { !$0.isEmpty }
            let link = rawURL.isEmpty ? nil : GoogleMapsURL(rawURL)

            var titleRank = title.isEmpty ? 0 : 2
            var coordinate: Coordinate?
            var source: ImportedPin.CoordinateSource?
            var coordinateRank = 0
            if let exact = link?.exactCoordinate {
                (coordinate, source, coordinateRank) = (exact, .exact, 3)
            }
            // A dropped pin's title is often just its coordinates: use them, and leave the
            // pin unnamed rather than calling it "-41.28, 174.77".
            if let stated = GoogleMapsURL.coordinatePair(title) {
                if coordinate == nil { (coordinate, source, coordinateRank) = (stated, .exact, 3) }
                title = ""
                titleRank = 0
            }
            if coordinate == nil, let rough = link?.approximateCoordinate {
                (coordinate, source, coordinateRank) = (rough, .approximate, 2)
            }
            if title.isEmpty, let fromLink = link?.placeName ?? link?.queryText {
                title = fromLink
                titleRank = 1
            }

            let hasIdentity = link?.cid != nil || link?.placeID != nil || link?.featureID != nil
            guard !title.isEmpty || coordinate != nil || hasIdentity else {
                let detail = rawURL.isEmpty ? note.map { String($0.prefix(80)) } : rawURL
                issues.append(TakeoutIssue(file: path, row: record.line, reason: .rowWithoutPlace, detail: detail))
                continue
            }
            let pin = ImportedPin(
                title: title, note: note, comment: comment, tags: tags, listNames: [listName],
                googleURL: link?.original, googleFeatureID: link?.featureID, googleCID: link?.cid,
                googlePlaceID: link?.placeID, coordinate: coordinate, coordinateSource: source
            )
            drafts.append(PinDraft(pin: pin, titleRank: titleRank, coordinateRank: coordinateRank, origin: origin))
        }
        record(path: path, listID: stem, listName: listName, kind: .savedList, fileKind: .savedList, drafts: drafts,
               metadata: metadata)
    }

    /// The header row and the column of each field, or nil when this is not a saved list.
    private static func locateColumns(_ records: [CSVRecord]) -> ([Column: Int], Int)? {
        let candidates = records.indices.filter { !records[$0].isBlank }.prefix(12)
        for index in candidates {
            let cells = records[index].fields.map { TakeoutText.folded($0) }
            guard let title = cells.firstIndex(of: "title"), let url = cells.firstIndex(of: "url") else { continue }
            var columns: [Column: Int] = [.title: title, .url: url]
            if let i = cells.firstIndex(of: "note") { columns[.note] = i }
            if let i = cells.firstIndex(of: "tags") { columns[.tags] = i }
            if let i = cells.firstIndex(of: "comment") { columns[.comment] = i }
            return (columns, index + 1)
        }
        // A localised header: fall back to Google's column order when the file has the
        // saved-list shape (four or five columns, Google Maps links in the third) and the
        // header is not one of the other Maps CSVs (followed places, feedback).
        guard let first = candidates.first else { return nil }
        let header = records[first].fields
        let folded = header.map { TakeoutText.folded($0) }
        guard header.count >= 4, header.count <= 6,
              !folded.contains(where: { ["place", "address", "feedback"].contains($0) })
        else { return nil }
        let isLink = { (record: CSVRecord) -> Bool in
            record.fields.count > 2 && Self.isGoogleMapsLink(record.fields[2])
        }
        let sample = records[first...].prefix(50)
        guard sample.contains(where: isLink) else { return nil }
        let positional: [Column: Int] = [.title: 0, .note: 1, .url: 2, .tags: 3, .comment: 4]
        return (positional, isLink(records[first]) ? first : first + 1)
    }

    private static func isGoogleMapsLink(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("google.") && (lower.contains("/maps") || lower.contains("maps.google"))
            || lower.contains("goo.gl/maps") || lower.contains("maps.app.goo.gl")
    }

    // MARK: - GeoJSON starred and labelled places

    private mutating func addJSON(_ data: Data, path: String) {
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) } catch {
            if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
                notRecognised(path, "An empty file")
            } else {
                unreadable(path, "Not valid JSON")
            }
            return
        }
        guard let root = object as? [String: Any], let features = root["features"] as? [Any] else {
            notRecognised(path, "A JSON file without places")
            return
        }
        let properties = features.map { (($0 as? [String: Any])?["properties"] as? [String: Any]) ?? [:] }
        guard !features.isEmpty else {
            notRecognised(path, "A GeoJSON file with no places")
            return
        }
        let reviewKeys: Set<String> = [
            "review_text_published", "review_text_draft", "five_star_rating_published", "five_star_rating_draft",
            "questions", "Review Comment", "Star Rating",
        ]
        let reviews = properties.filter { !reviewKeys.isDisjoint(with: $0.keys) }.count
        let linked = properties.filter { $0["google_maps_url"] != nil || $0["Google Maps URL"] != nil }.count
        let labelled = properties.filter {
            ($0["name"] != nil || $0["address"] != nil) && $0["google_maps_url"] == nil && $0["Google Maps URL"] == nil
        }.count
        let total = features.count
        if reviews * 2 >= total {
            notRecognised(path, "Google Maps reviews")
        } else if linked * 2 >= total {
            addStarred(features, properties, path: path)
        } else if labelled * 2 >= total {
            addLabelled(features, properties, path: path)
        } else {
            notRecognised(path, "A GeoJSON file without saved places")
        }
    }

    /// The text Google puts in `Comment` for starred places it has no location for.
    private static let noLocationComment = "no location information is available for this saved place"

    private mutating func addStarred(_ features: [Any], _ properties: [[String: Any]], path: String) {
        var drafts: [PinDraft] = []
        for (offset, p) in properties.enumerated() {
            let row = offset + 1
            let origin = PinOrigin(file: path, row: row)
            let location = p["location"] as? [String: Any]
            let legacy = p["Location"] as? [String: Any]
            let rawURL = Self.string(p["google_maps_url"]) ?? Self.string(p["Google Maps URL"])
            let link = rawURL.map(GoogleMapsURL.init)

            var title = ""
            var titleRank = 0
            if let name = Self.string(location?["name"]) ?? Self.string(p["Title"]) ?? Self.string(legacy?["Business Name"]) {
                title = TakeoutText.singleLine(name)
                titleRank = title.isEmpty ? 0 : 2
            }
            if title.isEmpty, let fromLink = link?.queryText ?? link?.placeName {
                title = fromLink
                titleRank = 1
            }

            var coordinate: Coordinate?
            var source: ImportedPin.CoordinateSource?
            var coordinateRank = 0
            switch Self.geometry(features[offset]) {
            case .valid(let c): (coordinate, source, coordinateRank) = (c, .exact, 4)
            case .invalid: issues.append(TakeoutIssue(file: path, row: row, reason: .invalidCoordinates, detail: title))
            case .unknown: break
            }
            if coordinate == nil, let geo = legacy?["Geo Coordinates"] as? [String: Any],
               let lat = Self.number(geo["Latitude"]), let lon = Self.number(geo["Longitude"]),
               let c = Coordinate.validated(lat: lat, lon: lon) {
                (coordinate, source, coordinateRank) = (c, .exact, 4)
            }
            if coordinate == nil, let exact = link?.exactCoordinate { (coordinate, source, coordinateRank) = (exact, .exact, 3) }
            if coordinate == nil, let rough = link?.approximateCoordinate { (coordinate, source, coordinateRank) = (rough, .approximate, 2) }

            var comment = TakeoutText.multiLine(Self.string(p["Comment"]))
            if let c = comment, c.lowercased().trimmingCharacters(in: .punctuationCharacters) == Self.noLocationComment {
                comment = nil
            }
            let address = TakeoutText.multiLine(Self.string(location?["address"]) ?? Self.string(legacy?["Address"]))
                .map(TakeoutText.singleLine)
            let country = (Self.string(location?["country_code"]) ?? Self.string(legacy?["Country Code"]))
                .map { $0.trimmingCharacters(in: .whitespaces).uppercased() }.flatMap { $0.count == 2 ? $0 : nil }
            let date = Self.date(p["date"]) ?? Self.date(p["Published"]) ?? Self.date(p["Updated"])

            let hasIdentity = link?.cid != nil || link?.placeID != nil
            guard !title.isEmpty || coordinate != nil || hasIdentity || address != nil else {
                issues.append(TakeoutIssue(file: path, row: row, reason: .rowWithoutPlace, detail: rawURL))
                continue
            }
            let pin = ImportedPin(
                title: title, comment: comment, listNames: [GoogleTakeout.starredListName], googleURL: rawURL,
                googleFeatureID: link?.featureID, googleCID: link?.cid, googlePlaceID: link?.placeID,
                coordinate: coordinate, coordinateSource: source, address: address, countryCode: country, savedAt: date
            )
            drafts.append(PinDraft(pin: pin, titleRank: titleRank, coordinateRank: coordinateRank, origin: origin))
        }
        record(path: path, listID: "starred", listName: GoogleTakeout.starredListName, kind: .starred,
               fileKind: .starredPlaces, drafts: drafts)
    }

    private mutating func addLabelled(_ features: [Any], _ properties: [[String: Any]], path: String) {
        var drafts: [PinDraft] = []
        for (offset, p) in properties.enumerated() {
            let row = offset + 1
            let title = TakeoutText.singleLine(Self.string(p["name"]) ?? "")
            let address = Self.string(p["address"]).map(TakeoutText.singleLine).flatMap { $0.isEmpty ? nil : $0 }
            var coordinate: Coordinate?
            switch Self.geometry(features[offset]) {
            case .valid(let c): coordinate = c
            case .invalid: issues.append(TakeoutIssue(file: path, row: row, reason: .invalidCoordinates, detail: title))
            case .unknown: break
            }
            guard !title.isEmpty || coordinate != nil || address != nil else {
                issues.append(TakeoutIssue(file: path, row: row, reason: .rowWithoutPlace))
                continue
            }
            let pin = ImportedPin(
                title: title, listNames: [GoogleTakeout.labelledListName], coordinate: coordinate,
                coordinateSource: coordinate == nil ? nil : .exact, address: address
            )
            drafts.append(PinDraft(pin: pin, coordinateRank: coordinate == nil ? 0 : 4, origin: PinOrigin(file: path, row: row)))
        }
        record(path: path, listID: "labelled", listName: GoogleTakeout.labelledListName, kind: .labelled,
               fileKind: .labelledPlaces, drafts: drafts)
    }

    private enum Geometry { case valid(Coordinate), invalid, unknown }

    /// GeoJSON point coordinates are [longitude, latitude]. [0, 0] means unknown.
    private static func geometry(_ feature: Any) -> Geometry {
        guard let geometry = (feature as? [String: Any])?["geometry"] as? [String: Any],
              let pair = geometry["coordinates"] as? [Any], pair.count >= 2,
              let lon = number(pair[0]), let lat = number(pair[1])
        else { return .unknown }
        if lat == 0 && lon == 0 { return .unknown }
        guard let c = Coordinate.validated(lat: lat, lon: lon) else { return .invalid }
        return .valid(c)
    }

    private static func string(_ value: Any?) -> String? {
        guard let s = value as? String else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
        if let s = value as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = string(value) else { return nil }
        if let d = try? Date(text, strategy: .iso8601) { return d }
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let d = try? Date(text, strategy: fractional) { return d }
        let dateOnly = Date.ISO8601FormatStyle().year().month().day()
        return try? Date(text, strategy: dateOnly)
    }

    // MARK: - Bookkeeping

    private mutating func record(
        path: String, listID: String, listName: String, kind: TakeoutList.Kind, fileKind: TakeoutFile.Kind,
        drafts: [PinDraft], metadata: ListMetadata = ListMetadata()
    ) {
        results.append(FileResult(
            path: path, listID: listID, listName: listName, listKind: kind, drafts: drafts, metadata: metadata
        ))
        files.append(TakeoutFile(path: path, kind: fileKind, listName: listName, placeCount: drafts.count))
    }

    private mutating func notRecognised(_ path: String, _ detail: String) {
        issues.append(TakeoutIssue(file: path, reason: .fileNotRecognised, detail: detail))
        files.append(TakeoutFile(path: path, kind: .notSavedPlaces, placeCount: 0))
    }

    private mutating func unreadable(_ path: String, _ detail: String) {
        issues.append(TakeoutIssue(file: path, reason: .fileUnreadable, detail: detail))
        files.append(TakeoutFile(path: path, kind: .unreadable, placeCount: 0))
    }

    func finish() -> TakeoutImport {
        func kindRank(_ k: TakeoutList.Kind) -> Int {
            switch k {
            case .starred: 0
            case .savedList: 1
            case .labelled: 2
            }
        }
        let ordered = results.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if kindRank(x.listKind) != kindRank(y.listKind) { return kindRank(x.listKind) < kindRank(y.listKind) }
            let byName = x.listName.localizedStandardCompare(y.listName)
            if byName != .orderedSame { return byName == .orderedAscending }
            if x.path != y.path { return x.path < y.path }
            return a.offset < b.offset
        }.map(\.element)

        let merged = PinMerger.merge(ordered.flatMap(\.drafts))
        var issues = self.issues
        for duplicate in merged.duplicates {
            issues.append(TakeoutIssue(
                file: duplicate.origin?.file ?? "", row: duplicate.origin?.row, reason: .duplicateInList,
                detail: duplicate.title.isEmpty ? nil : duplicate.title
            ))
        }
        for (pin, origin) in zip(merged.pins, merged.origins) where pin.needsGeocoding && pin.geocodeQuery == nil {
            issues.append(TakeoutIssue(
                file: origin?.file ?? "", row: origin?.row, reason: .cannotLocate, detail: pin.googleURL
            ))
        }

        var lists: [TakeoutList] = []
        var seen = Set<String>()
        var counts: [String: Int] = [:]
        for pin in merged.pins {
            for name in pin.listNames { counts[name, default: 0] += 1 }
        }
        for result in ordered where seen.insert(result.listName).inserted {
            // Split exports can carry the same list twice: take the first metadata found.
            let metadata = ordered.first { $0.listName == result.listName && ($0.metadata.description != nil
                || !$0.metadata.tags.isEmpty || $0.metadata.comment != nil) }?.metadata ?? result.metadata
            lists.append(TakeoutList(
                id: result.listID, name: result.listName, kind: result.listKind, count: counts[result.listName] ?? 0,
                description: metadata.description, tags: metadata.tags, comment: metadata.comment
            ))
        }
        return TakeoutImport(pins: merged.pins, lists: lists, files: files, issues: issues, ignoredFileCount: ignored)
    }

    // MARK: - Names and formats

    /// "Takeout/Saved/Want to go.csv" to "Want to go", NFC.
    static func stem(_ path: String) -> String {
        let file = path.split(separator: "/").last.map(String.init) ?? path
        return TakeoutText.singleLine((file as NSString).deletingPathExtension)
    }

    /// "Default list" to the unnamed-list name; Google's "(1)" de-duplication suffix (written
    /// with no space, "Default list(1)") to " 2", so every file keeps a distinct name. A name
    /// with a space before the bracket, such as "Trip (2)", is the person's own and is kept.
    static func listName(forStem stem: String) -> String {
        var base = stem
        var copy = 0
        if let m = stem.wholeMatch(of: /(.*\S)\((\d{1,3})\)/), let n = Int(m.output.2) {
            base = String(m.output.1)
            copy = n
        }
        if base.caseInsensitiveCompare("Default list") == .orderedSame { base = GoogleTakeout.unnamedListName }
        if base.isEmpty { base = GoogleTakeout.unnamedListName }
        return copy > 0 ? "\(base) \(copy + 1)" : base
    }

    private static func format(forExtension ext: String) -> Format? {
        switch ext.lowercased() {
        case "csv": .csv
        case "json", "geojson": .json
        case "zip": .zip
        default: nil
        }
    }

    private static func sniff(_ data: Data) -> Format {
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0x50, 0x4B, 0x05, 0x06]) { return .zip }
        let first = data.first(where: { ![0x20, 0x0A, 0x0D, 0x09, 0xEF, 0xBB, 0xBF].contains($0) })
        return first == UInt8(ascii: "{") || first == UInt8(ascii: "[") ? .json : .csv
    }

    /// macOS metadata that Finder adds when re-zipping: never content.
    private static func isJunk(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        if parts.contains("__MACOSX") { return true }
        guard let file = parts.last else { return true }
        return file.hasPrefix("._") || file == ".DS_Store"
    }

    private static func describe(_ error: ZipError) -> String {
        switch error {
        case .notAZipArchive: "Not a zip archive"
        case .truncated: "The archive is incomplete"
        case .corrupt: "The archive is damaged"
        case .multiDiskArchive: "Split zip archives are not supported"
        case .tooManyEntries, .centralDirectoryTooLarge: "The archive is too large"
        case .entryTooLarge: "The file is too large"
        case .encryptedEntry: "The file is encrypted"
        case .unsupportedCompression: "The file uses an unsupported compression method"
        case .sizeMismatch, .checksumMismatch: "The file is damaged"
        case .unreadable(let reason): reason
        }
    }
}

import Foundation

/// What can be read from a Google Maps link without a network: ids, coordinates and names.
///
/// Shapes seen in real Takeout exports (checked 2026-12-15) and handled here:
///   - `https://www.google.com/maps/place/Name+With+Plus/data=!4m2!3m1!1s0x<A>:0x<B>`
///     (saved lists; the name can be empty: `/maps/place//data=...`)
///   - `https://www.google.com/maps/search/<lat>,<lng>` (dropped pins in saved lists)
///   - `http://maps.google.com/?cid=<decimal>` (starred places with a location)
///   - `http://maps.google.com/?q=<text>&ftid=0x<A>:0x<B>`, `?q=<lat>,<lng>`, `?q&ftid=...`
///     (starred places without a location)
/// Also handled because Google Maps produces them when sharing: `@lat,lng,zoom` viewports,
/// `!3d<lat>!4d<lng>` place markers, `ll=`, `query=`, `query_place_id=`, `daddr=`.
public struct GoogleMapsURL: Hashable, Sendable {
    /// The link exactly as given.
    public let original: String
    /// `0x<A>:0x<B>` in lowercase. `A` is an approximate S2 cell, `B` is the cid in hex.
    public let featureID: String?
    /// The decimal place id from `cid=`, or derived from the second half of the feature id.
    public let cid: String?
    /// A Places API id ("ChIJ..."), when the link carries one.
    public let placeID: String?
    /// Coordinates the link states outright: a dropped pin, a `q=` or `ll=` point, or a
    /// `!3d!4d` place marker.
    public let exactCoordinate: Coordinate?
    /// The rough position from the feature id's S2 cell, or failing that the `@` map centre.
    /// See `S2Cell` for how rough.
    public let approximateCoordinate: Coordinate?
    /// The name in `/maps/place/<name>/`, decoded. Nil when empty or only coordinates.
    public let placeName: String?
    /// The text of `q=` or `query=`, decoded, when it is a name or address, not coordinates.
    public let queryText: String?

    public init(_ link: String) {
        original = link
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let (path, query) = Self.split(trimmed)
        let decodedPath = Self.decode(path, plusIsSpace: false)

        var items: [String: String] = [:]
        for (key, value) in query where items[key] == nil { items[key] = value }

        let feature = Self.scanFeatureID(Self.decode(trimmed, plusIsSpace: false))
        featureID = feature

        if let raw = items["cid"], raw.count <= 20, let value = UInt64(raw) {
            cid = String(value)
        } else if let feature, let hexB = feature.split(separator: ":").last,
                  let value = UInt64(hexB.dropFirst(2), radix: 16), value != 0 {
            cid = String(value)
        } else {
            cid = nil
        }

        if let id = items["query_place_id"] ?? items["place_id"], Self.isPlaceID(id) {
            placeID = id
        } else if let q = items["q"], q.hasPrefix("place_id:"), Self.isPlaceID(String(q.dropFirst(9))) {
            placeID = String(q.dropFirst(9))
        } else {
            placeID = nil
        }

        // Exact coordinates, most specific first.
        var exact: Coordinate?
        if let marker = Self.lastMarker(in: decodedPath) {
            exact = marker
        }
        if exact == nil {
            let segments = decodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            for (index, segment) in segments.enumerated() where segment == "search" || segment == "place" {
                if index + 1 < segments.count, let point = Self.coordinatePair(segments[index + 1]) {
                    exact = point
                    break
                }
            }
        }
        if exact == nil {
            for key in ["q", "query", "ll", "sll", "daddr", "destination", "center"] {
                if let value = items[key], let point = Self.coordinatePair(value) {
                    exact = point
                    break
                }
            }
        }
        exactCoordinate = exact

        // Approximate: the feature id's cell, then the viewport centre.
        var approximate: Coordinate?
        if let feature, let hexA = feature.split(separator: ":").first,
           let cell = S2Cell(hex: hexA), cell.level >= 10 {
            approximate = Coordinate.validated(lat: cell.center.lat, lon: cell.center.lon)
        }
        if approximate == nil, let viewport = Self.viewport(in: decodedPath) {
            approximate = viewport
        }
        approximateCoordinate = approximate

        placeName = Self.placeName(in: path)
        if let q = items["q"] ?? items["query"], !q.isEmpty, !q.hasPrefix("place_id:"),
           Self.coordinatePair(q) == nil {
            queryText = TakeoutText.singleLine(q)
        } else {
            queryText = nil
        }
    }

    /// A comparison key that ignores scheme, `www.`, the `maps.google.com` spelling, map
    /// viewports, tracking parameters and case. Nil when the link has nothing that names a
    /// place (for example a bare `https://www.google.com`).
    public var normalisedKey: String? {
        let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let (path, query) = Self.split(trimmed)
        var segments = Self.decode(path, plusIsSpace: true).lowercased()
            .split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !segments.isEmpty else { return nil }
        // segments[0] is the host after splitting off the scheme.
        var host = segments.removeFirst()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if host == "maps.google.com" {
            host = "google.com"
            if segments.first != "maps" { segments.insert("maps", at: 0) }
        }
        segments = segments.filter { !$0.isEmpty && !$0.hasPrefix("@") && !$0.hasPrefix("data=") }
        let kept = ["cid", "ftid", "q", "query", "query_place_id", "place_id", "ll"]
        let items = query.filter { kept.contains($0.0) && !$0.1.isEmpty }
            .map { "\($0.0)=\($0.1.lowercased())" }.sorted()
        let meaningful = segments.filter { $0 != "maps" && $0 != "place" && $0 != "search" }
        guard !meaningful.isEmpty || !items.isEmpty else { return nil }
        var key = host + "/" + segments.joined(separator: "/")
        if !items.isEmpty { key += "?" + items.joined(separator: "&") }
        return key
    }

    // MARK: - Parsing helpers

    /// Host and path without the scheme, and decoded query items (keys lowercased).
    private static func split(_ link: String) -> (String, [(String, String)]) {
        var rest = Substring(link)
        if let fragment = rest.firstIndex(of: "#") { rest = rest[..<fragment] }
        if let scheme = rest.range(of: "://") { rest = rest[scheme.upperBound...] }
        var query: [(String, String)] = []
        var path = rest
        if let mark = rest.firstIndex(of: "?") {
            path = rest[..<mark]
            for pair in rest[rest.index(after: mark)...].split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let key = decode(String(parts[0]), plusIsSpace: true).lowercased()
                let value = parts.count > 1 ? decode(String(parts[1]), plusIsSpace: true) : ""
                query.append((key, value))
            }
        }
        return (String(path), query)
    }

    static func decode(_ text: String, plusIsSpace: Bool) -> String {
        guard text.utf8.contains(where: { $0 == UInt8(ascii: "%") || (plusIsSpace && $0 == UInt8(ascii: "+")) }) else {
            return text
        }
        let spaced = plusIsSpace ? text.replacingOccurrences(of: "+", with: " ") : text
        return spaced.removingPercentEncoding ?? spaced
    }

    private static func isPlaceID(_ id: String) -> Bool {
        id.count >= 10 && id.count <= 512 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    // Hand-written scanners rather than Regex: an import runs these a few times per row on
    // thousands of rows, and Regex is an order of magnitude slower in debug builds.

    /// The first `0x<1-16 hex>:0x<1-16 hex>`, lowercased. Nil for Google's `0x0:0x0` placeholder.
    static func scanFeatureID(_ text: String) -> String? {
        let b = Array(text.utf8)
        func hexRun(from start: Int) -> Int {
            var i = start
            while i < b.count, i - start < 17, b[i].isHexDigit { i += 1 }
            return i - start
        }
        var i = 0
        while i + 6 <= b.count {
            if b[i] == UInt8(ascii: "0"), b[i + 1] | 0x20 == UInt8(ascii: "x") {
                let aLength = hexRun(from: i + 2)
                let colon = i + 2 + aLength
                if (1...16).contains(aLength), colon + 2 < b.count, b[colon] == UInt8(ascii: ":"),
                   b[colon + 1] == UInt8(ascii: "0"), b[colon + 2] | 0x20 == UInt8(ascii: "x") {
                    let bLength = hexRun(from: colon + 3)
                    if (1...16).contains(bLength) {
                        let a = String(decoding: b[(i + 2)..<colon], as: UTF8.self).lowercased()
                        let h = String(decoding: b[(colon + 3)..<(colon + 3 + bLength)], as: UTF8.self).lowercased()
                        guard UInt64(a, radix: 16) != 0, UInt64(h, radix: 16) != 0 else { return nil }
                        return "0x\(a):0x\(h)"
                    }
                }
            }
            i += 1
        }
        return nil
    }

    /// A decimal degree at `i`: optional minus, 1 to 3 digits, optional fraction. Advances `i`.
    private static func scanDegree(_ b: [UInt8], _ i: inout Int) -> Double? {
        let start = i
        if i < b.count, b[i] == UInt8(ascii: "-") { i += 1 }
        let intStart = i
        while i < b.count, b[i].isDigit { i += 1 }
        guard (1...3).contains(i - intStart) else { i = start; return nil }
        if i < b.count, b[i] == UInt8(ascii: ".") {
            let fractionStart = i + 1
            var j = fractionStart
            while j < b.count, b[j].isDigit { j += 1 }
            if j > fractionStart { i = j }
        }
        return Double(String(decoding: b[start..<i], as: UTF8.self))
    }

    private static func skipSpaces(_ b: [UInt8], _ i: inout Int) {
        while i < b.count, b[i] == UInt8(ascii: " ") || b[i] == UInt8(ascii: "\t") { i += 1 }
    }

    /// "lat,lng" with optional spaces, plus signs or a `loc:` prefix, and nothing else.
    static func coordinatePair(_ text: String) -> Coordinate? {
        // Cheap rejection before decoding: a pair starts with a sign, a digit, a space or "loc:".
        guard let first = text.utf8.first(where: { $0 != UInt8(ascii: " ") && $0 != UInt8(ascii: "+") }),
              first == UInt8(ascii: "-") || first.isDigit || first == UInt8(ascii: "l") || first == UInt8(ascii: "%")
        else { return nil }
        let b = Array(decode(text, plusIsSpace: true).utf8)
        var i = 0
        skipSpaces(b, &i)
        if b.count - i >= 4, b[i..<(i + 4)].elementsEqual("loc:".utf8) { i += 4 }
        skipSpaces(b, &i)
        guard let lat = scanDegree(b, &i) else { return nil }
        skipSpaces(b, &i)
        guard i < b.count, b[i] == UInt8(ascii: ",") else { return nil }
        i += 1
        skipSpaces(b, &i)
        guard let lon = scanDegree(b, &i) else { return nil }
        skipSpaces(b, &i)
        guard i == b.count else { return nil }
        return Coordinate.validated(lat: lat, lon: lon)
    }

    /// The last `!3d<lat>!4d<lng>` pair: Google appends the place marker after any others.
    private static func lastMarker(in path: String) -> Coordinate? {
        let b = Array(path.utf8)
        var found: Coordinate?
        var i = 0
        while i + 3 <= b.count {
            if b[i] == UInt8(ascii: "!"), b[i + 1] == UInt8(ascii: "3"), b[i + 2] == UInt8(ascii: "d") {
                var j = i + 3
                if let lat = scanDegree(b, &j), j + 3 <= b.count, b[j] == UInt8(ascii: "!"),
                   b[j + 1] == UInt8(ascii: "4"), b[j + 2] == UInt8(ascii: "d") {
                    j += 3
                    if let lon = scanDegree(b, &j), let c = Coordinate.validated(lat: lat, lon: lon) { found = c }
                }
            }
            i += 1
        }
        return found
    }

    /// The map centre in `/@lat,lng,zoom`.
    private static func viewport(in path: String) -> Coordinate? {
        let b = Array(path.utf8)
        var i = 0
        while i + 2 <= b.count {
            if b[i] == UInt8(ascii: "/"), b[i + 1] == UInt8(ascii: "@") {
                var j = i + 2
                if let lat = scanDegree(b, &j), j < b.count, b[j] == UInt8(ascii: ",") {
                    j += 1
                    if let lon = scanDegree(b, &j) { return Coordinate.validated(lat: lat, lon: lon) }
                }
            }
            i += 1
        }
        return nil
    }

    private static func placeName(in rawPath: String) -> String? {
        let segments = rawPath.split(separator: "/", omittingEmptySubsequences: false)
        guard let index = segments.firstIndex(of: "place"), index + 1 < segments.count else { return nil }
        let raw = String(segments[index + 1])
        guard !raw.isEmpty, !raw.hasPrefix("@"), !raw.hasPrefix("data=") else { return nil }
        let name = TakeoutText.singleLine(decode(raw, plusIsSpace: true))
        guard !name.isEmpty, coordinatePair(name) == nil else { return nil }
        return name
    }
}

extension Coordinate {
    /// Nil for non-finite values, values out of range, and exactly 0,0 (Google's "unknown").
    static func validated(lat: Double, lon: Double) -> Coordinate? {
        guard lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        guard !(lat == 0 && lon == 0) else { return nil }
        return Coordinate(lat: lat, lon: lon)
    }
}

/// Clean-up for user-written text from exports.
enum TakeoutText {
    /// Trimmed, NFC, line breaks and runs of whitespace collapsed to single spaces.
    static func singleLine(_ text: String) -> String {
        // Fast path for the common case: ASCII with single spaces and nothing to trim.
        let bytes = text.utf8
        if bytes.allSatisfy({ $0 >= 0x21 && $0 < 0x7F || $0 == 0x20 }),
           bytes.first != 0x20, bytes.last != 0x20, !text.contains("  ") {
            return text
        }
        return text.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }

    /// Trimmed, NFC, CRLF and CR turned into LF, internal line breaks kept. Nil when empty.
    static func multiLine(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let trimmed = unified.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// For matching names: case, diacritics (Taupō = Taupo) and punctuation ignored.
    static func folded(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let kept = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }
}

extension UInt8 {
    fileprivate var isDigit: Bool { self >= 0x30 && self <= 0x39 }
    fileprivate var isHexDigit: Bool { isDigit || (self | 0x20 >= 0x61 && self | 0x20 <= 0x66) }
}

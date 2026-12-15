import Foundation

/// RFC 4180 CSV, read leniently, for Google Takeout's saved-list files.
///
/// Handles: a UTF-8 byte order mark, UTF-16 with a BOM, CRLF, LF and lone CR line endings,
/// quoted fields with embedded commas, doubled quotes and line breaks, blank lines, and
/// records of uneven length. Leniency where the RFC is strict: a quote inside an unquoted
/// field is kept as text, text after a closing quote is appended to the field, and a quote
/// left open at the end of the file closes there (and is reported).
struct CSVRecord: Hashable, Sendable {
    var fields: [String]
    /// 1-based line on which the record starts, for messages.
    var line: Int

    var isBlank: Bool { fields.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
}

struct CSVDocument: Hashable, Sendable {
    var records: [CSVRecord]
    /// True when the file ended inside a quoted field.
    var hadUnterminatedQuote: Bool
    /// True when the bytes were not valid UTF-8 and were read as Windows-1252 instead.
    var usedFallbackEncoding: Bool
}

enum CSV {
    static func parse(_ data: Data) -> CSVDocument {
        let (bytes, fallback) = utf8Bytes(data)
        var records: [CSVRecord] = []
        var fields: [String] = []
        var field: [UInt8] = []
        var line = 1
        var recordLine = 1
        var inQuotes = false
        var fieldWasQuoted = false
        var i = 0
        let n = bytes.count
        let quote = UInt8(ascii: "\""), comma = UInt8(ascii: ","), cr = UInt8(ascii: "\r"), lf = UInt8(ascii: "\n")

        func finishField() {
            fields.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)
            fieldWasQuoted = false
        }
        func finishRecord() {
            finishField()
            records.append(CSVRecord(fields: fields, line: recordLine))
            fields.removeAll(keepingCapacity: true)
        }

        while i < n {
            let b = bytes[i]
            if inQuotes {
                if b == quote {
                    if i + 1 < n, bytes[i + 1] == quote {
                        field.append(quote)
                        i += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    if b == lf || (b == cr && !(i + 1 < n && bytes[i + 1] == lf)) { line += 1 }
                    field.append(b)
                }
                i += 1
                continue
            }
            switch b {
            case quote where field.isEmpty && !fieldWasQuoted:
                inQuotes = true
                fieldWasQuoted = true
            case comma:
                finishField()
            case cr, lf:
                if b == cr, i + 1 < n, bytes[i + 1] == lf { i += 1 }
                finishRecord()
                line += 1
                recordLine = line
            default:
                field.append(b)
            }
            i += 1
        }
        let unterminated = inQuotes
        if !field.isEmpty || !fields.isEmpty || fieldWasQuoted { finishRecord() }
        return CSVDocument(records: records, hadUnterminatedQuote: unterminated, usedFallbackEncoding: fallback)
    }

    /// UTF-8 bytes without a BOM. UTF-16 with a BOM is transcoded; invalid UTF-8 is read as
    /// Windows-1252 so nothing is lost to replacement characters.
    private static func utf8Bytes(_ data: Data) -> ([UInt8], Bool) {
        let raw = [UInt8](data)
        if raw.starts(with: [0xEF, 0xBB, 0xBF]) { return (Array(raw.dropFirst(3)), false) }
        if raw.starts(with: [0xFF, 0xFE]) || raw.starts(with: [0xFE, 0xFF]) {
            if let text = String(data: data, encoding: .utf16) { return (Array(text.utf8), false) }
        }
        if String(validatingUTF8Bytes: raw) != nil { return (raw, false) }
        if let text = String(data: data, encoding: .windowsCP1252) { return (Array(text.utf8), true) }
        return (raw, true)
    }
}

extension String {
    /// Nil when the bytes are not valid UTF-8.
    fileprivate init?(validatingUTF8Bytes bytes: [UInt8]) {
        guard let s = String(validating: bytes, as: UTF8.self) else { return nil }
        self = s
    }
}

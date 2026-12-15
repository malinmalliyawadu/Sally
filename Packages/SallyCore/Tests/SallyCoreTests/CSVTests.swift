import Foundation
import Testing
@testable import SallyCore

@Suite("CSV")
struct CSVTests {
    static let cases: [(String, [[String]])] = [
        ("a,b,c\n1,2,3\n", [["a", "b", "c"], ["1", "2", "3"]]),
        ("a,b\r\n1,2\r\n", [["a", "b"], ["1", "2"]]),
        ("a,b\r1,2", [["a", "b"], ["1", "2"]]),
        ("a,b", [["a", "b"]]),
        ("\"x, y\",z\n", [["x, y", "z"]]),
        ("\"say \"\"hi\"\"\",z\n", [["say \"hi\"", "z"]]),
        ("\"line one\nline two\",z\n", [["line one\nline two", "z"]]),
        ("\"crlf\r\ninside\",z\r\n", [["crlf\r\ninside", "z"]]),
        (",,,,\n", [["", "", "", "", ""]]),
        ("a\n\nb\n", [["a"], [""], ["b"]]),
        ("\"\",x\n", [["", "x"]]),
        ("ab\"c,d\n", [["ab\"c", "d"]]),           // stray quote inside an unquoted field kept
        ("\"ab\"c,d\n", [["abc", "d"]]),           // text after a closing quote appended
        ("Taupō ♨️,Ōtaki\n", [["Taupō ♨️", "Ōtaki"]]),
        ("a,b,c\n1\n", [["a", "b", "c"], ["1"]]),  // uneven records kept as they are
        ("", []),
        ("\n", [[""]]),
    ]

    @Test(arguments: cases)
    func `parses RFC 4180 and the lenient cases`(input: String, expected: [[String]]) {
        #expect(CSV.parse(Data(input.utf8)).records.map(\.fields) == expected)
    }

    @Test func `a byte order mark is removed`() {
        let doc = CSV.parse(Data([0xEF, 0xBB, 0xBF]) + Data("Title,URL\n".utf8))
        #expect(doc.records.first?.fields == ["Title", "URL"])
    }

    @Test func `UTF-16 with a BOM is transcoded`() throws {
        let data = try #require("Title,URL\nTaupō,x\n".data(using: .utf16))
        #expect(CSV.parse(data).records.map(\.fields) == [["Title", "URL"], ["Taupō", "x"]])
    }

    @Test func `invalid UTF-8 falls back to Windows-1252 and says so`() {
        let doc = CSV.parse(Data([0x43, 0x61, 0x66, 0xE9, 0x2C, 0x78, 0x0A])) // "Caf\xE9,x"
        #expect(doc.records.first?.fields == ["Café", "x"])
        #expect(doc.usedFallbackEncoding)
    }

    @Test func `an unterminated quote closes at the end and is reported`() {
        let doc = CSV.parse(Data("a,\"open\nstill open".utf8))
        #expect(doc.records.map(\.fields) == [["a", "open\nstill open"]])
        #expect(doc.hadUnterminatedQuote)
    }

    @Test func `records know the line they start on`() {
        let doc = CSV.parse(Data("h\n\"two\nlines\"\nnext\r\nlast".utf8))
        #expect(doc.records.map(\.line) == [1, 2, 4, 5])
    }
}

// Google Takeout saved places.
//
// Fixtures are invented places (real New Zealand names, made-up ids generated with an S2
// encoder so feature ids decode to the right spot) in the shapes real exports use. They live
// in Fixtures/Takeout (an unzipped export), Fixtures/TakeoutLegacy, Fixtures/TakeoutLocalised,
// and the two zips built from them with /usr/bin/zip (Info-ZIP 3.0): `zip -r -X` and
// `zip -fz -r -X` (ZIP64 records).
//
// Sources for the formats:
//   - Malin's own exports, read on 2026-12-15 for shape only (no values copied): the "Saved"
//     product (Saved/<List>.csv: header Title,Note,URL,Tags,Comment, then a row with no title
//     or link that holds the list's own tags (empty cells when it has none), LF, no BOM, "Default list(1)" file names, /maps/place/<name>/data=!4m2!3m1!1s0x..:0x..
//     links, /maps/search/<lat>,<lng> dropped pins), "Maps (your places)" (Saved Places.json,
//     Reviews.json) and "Maps" (Labeled places.json, Your local followed places.csv with
//     header Place,Address,URL, Your personalization feedback.csv with Place,Feedback,URL,
//     an empty Requests for services.json).
//   - Google Data Portability schema reference, "Saved":
//     https://developers.google.com/data-portability/schema-reference/save (title, note,
//     URL, semicolon-separated tags, comment; an optional collection description line).
//   - Google Data Portability schema reference, "Maps (your places)":
//     https://developers.google.com/data-portability/schema-reference/local_actions
//     (geometry [lng, lat], 0 when unknown; date; google_maps_url; location.name, address,
//     country_code; review_text_* and five_star_rating_* for reviews).
//   - json2kml by dmsza, https://github.com/dmsza/json2kml (older Saved Places.json with
//     properties Title and Location.Address).
//   - GPSBabel mailing list, https://sourceforge.net/p/gpsbabel/mailman/message/58803359
//     (a "Want to go" row with a /maps/place/<name>/data=!4m2!3m1!1s0x..:0x.. link).
//   - Kasuboski, "Exporting Google Saved Places", https://dev.to/kasuboski/exporting-google-saved-places-354n
//     (CSV rows carry a name and a URL with no coordinates).
// The older Saved Places.json keys "Business Name", "Geo Coordinates", "Country Code",
// "Published" and "Updated" come from the task brief and could not be confirmed from a
// public sample; they are supported but unverified.

import Foundation
import Testing
@testable import SallyCore

@Suite("Google Takeout")
struct GoogleTakeoutTests {
    static func sample() throws -> TakeoutImport {
        try GoogleTakeout.importArchive(data: fixtureData(ZipArchiveTests.sampleZip))
    }

    static func pin(_ result: TakeoutImport, _ title: String) throws -> ImportedPin {
        try #require(result.pins.first { $0.title == title }, "no pin titled \(title)")
    }

    // MARK: - A whole export

    @Test func `a full export yields every list in a stable order with merged counts`() throws {
        let result = try Self.sample()
        #expect(result.lists.map(\.name) == [
            "Starred places", "Coromandel loop", "Favorite places", "Old four column",
            "Unnamed list", "Unnamed list 2", "Unnamed list 3", "Want to go", "Labelled places",
        ])
        #expect(result.lists.map(\.count) == [7, 3, 2, 4, 1, 1, 0, 10, 2])
        #expect(result.lists.map(\.id) == [
            "starred", "Coromandel loop", "Favorite places", "Old four column",
            "Default list", "Default list(1)", "Default list(2)", "Want to go", "labelled",
        ])
        #expect(result.lists.first?.kind == .starred)
        // The list's own row (no title, no link) and description line are list metadata.
        let wantToGo = try #require(result.lists.first { $0.id == "Want to go" })
        #expect(wantToGo.tags == ["Summer 2026"] && wantToGo.description == nil && wantToGo.comment == nil)
        let loop = try #require(result.lists.first { $0.id == "Coromandel loop" })
        #expect(loop.description == "Road trip over Labour Weekend" && loop.tags.isEmpty)
        #expect(result.lists.last?.kind == .labelled)
        #expect(result.pins.count == 27)
        #expect(Set(result.pins.map(\.stableKey)).count == result.pins.count)
        #expect(result.pins.allSatisfy { !$0.listNames.isEmpty })
        #expect(!result.foundNoSavedPlaces)
        #expect(result.ignoredFileCount == 1) // archive_browser.html
    }

    @Test func `nothing is dropped without an issue saying why`() throws {
        let result = try Self.sample()
        let issues = Set(result.issues.map { "\($0.reason.rawValue) \($0.file) \($0.row.map(String.init) ?? "-")" })
        #expect(issues == [
            "rowWithoutPlace Takeout/Maps (your places)/Saved Places.json 7",
            "invalidCoordinates Takeout/Maps (your places)/Saved Places.json 8",
            "rowWithoutPlace Takeout/Saved/Want to go.csv 13",
            "duplicateInList Takeout/Saved/Want to go.csv 14",
            "cannotLocate Takeout/Saved/Old four column.csv 5",
            "fileNotRecognised Takeout/Maps (your places)/Reviews.json -",
            "fileNotRecognised Takeout/Maps/Commute settings/Commute settings.json -",
            "fileNotRecognised Takeout/Maps/Requests for services/Requests for services.json -",
            "fileNotRecognised Takeout/Maps/Your local followed places/Your local followed places.csv -",
            "fileNotRecognised Takeout/Maps/Your personalization feedback/Your personalization feedback.csv -",
        ])
        #expect(result.issues.count == issues.count)
        #expect(result.issues.first { $0.file.hasSuffix("Reviews.json") }?.detail == "Google Maps reviews")

        let kinds = Dictionary(result.files.map { ($0.path, $0.kind) }, uniquingKeysWith: { a, _ in a })
        #expect(kinds["Takeout/Maps (your places)/Saved Places.json"] == .starredPlaces)
        #expect(kinds["Takeout/Maps/My labeled places/Labeled places.json"] == .labelledPlaces)
        #expect(kinds["Takeout/Saved/Default list(2).csv"] == .savedList)
        #expect(kinds["Takeout/Maps (your places)/Reviews.json"] == .notSavedPlaces)
        #expect(result.files.first { $0.path.hasSuffix("Want to go.csv") }?.placeCount == 11)
    }

    @Test func `the same place in several lists becomes one pin that remembers all of them`() throws {
        let cove = try Self.pin(Self.sample(), "Cathedral Cove")
        #expect(cove.listNames == ["Starred places", "Favorite places", "Want to go"])
        #expect(cove.googleCID == "5720950479081195812")
        #expect(cove.googleFeatureID == "0x6d724319b99b2921:0x4f64e6265b3c4924")
        #expect(cove.coordinateSource == .exact) // the starred geometry beats the feature id
        #expect(cove.coordinate == Coordinate(lat: -36.8277, lon: 175.7905))
        #expect(cove.note == "Best at sunrise\n\nSecond save")
        #expect(cove.tags == ["Favourite", "Coromandel", "Beach"])
        #expect(cove.address == "Hahei 3591, New Zealand")
        #expect(cove.countryCode == nil)
        #expect(cove.savedAt == iso("2019-11-12T01:02:03Z"))
        #expect(cove.stableKey == "cid:5720950479081195812")

        let tePapa = try Self.pin(Self.sample(), "Te Papa Tongarewa")
        #expect(tePapa.listNames == ["Starred places", "Old four column"])
        #expect(tePapa.countryCode == "NZ")
    }

    @Test func `saved-list rows: names, notes, tags and positions`() throws {
        let result = try Self.sample()

        let beach = try Self.pin(result, "Hot Water Beach, Coromandel")
        #expect(beach.note == "Dig at low tide")
        #expect(beach.tags == ["Coromandel"])
        #expect(beach.coordinateSource == .approximate)
        #expect(beach.canRefine && !beach.needsGeocoding && !beach.needsName)
        #expect(beach.geocodeQuery == "Hot Water Beach, Coromandel")
        #expect(try Geo.distance(#require(beach.coordinate), Coordinate(lat: -36.8885, lon: 175.8241)) < 1)

        let pie = try Self.pin(result, "Fairlie Bakehouse")
        #expect(pie.note == "Ask for the \"salmon\" pie\nOpen from 7:30")
        #expect(pie.tags == ["Food", "Canterbury"])

        let springs = try Self.pin(result, "Taupō Hot Springs ♨️")
        #expect(springs.title.unicodeScalars.contains("\u{014D}")) // precomposed ō kept

        // The Title column wins over the name in the link.
        #expect(result.pins.contains { $0.title == "Fergburger" })
        #expect(!result.pins.contains { $0.title == "Fergburger Queenstown" })

        // A dropped pin titled with its coordinates: exact position, no name.
        let dropped = try #require(result.pins.first { $0.googleURL?.hasSuffix("/maps/search/-36.891500,175.810100") == true })
        #expect(dropped.title.isEmpty && dropped.needsName)
        #expect(dropped.coordinate == Coordinate(lat: -36.8915, lon: 175.8101) && dropped.coordinateSource == .exact)
        #expect(!dropped.canRefine && dropped.geocodeQuery == nil)

        let lookout = try Self.pin(result, "Mt Cook lookout")
        #expect(lookout.coordinateSource == .exact)
        #expect(lookout.coordinate == Coordinate(lat: -43.735112, lon: 170.09622))

        // A place Google no longer names: only the feature id.
        let unnamed = try #require(result.pins.first { $0.googleFeatureID == "0x6d6aff06f3bba71d:0x4325320383571c83" })
        #expect(unnamed.needsName && unnamed.coordinateSource == .approximate && !unnamed.canRefine)

        // No usable link: kept, to be found by name.
        let cafe = try Self.pin(result, "Mystery café")
        #expect(cafe.needsGeocoding && cafe.googleURL == nil && cafe.geocodeQuery == "Mystery café")
        let raglan = try Self.pin(result, "Somewhere in Raglan")
        #expect(raglan.needsGeocoding && raglan.googleURL == "https://www.google.com")
    }

    @Test func `starred places with and without a location`() throws {
        let result = try Self.sample()
        let starred = result.pins.filter { $0.listNames.first == "Starred places" }
        #expect(starred.count == 7)

        let lyall = try Self.pin(result, "Lyall Bay Beach, Wellington 6022, New Zealand")
        #expect(lyall.comment == nil) // Google's "No location information" boilerplate is not a comment
        #expect(lyall.coordinateSource == .approximate && lyall.canRefine)
        #expect(lyall.savedAt == iso("2020-12-14T04:51:55Z"))
        #expect(lyall.googleURL?.hasPrefix("http://maps.google.com/?q=Lyall+Bay+Beach") == true) // untouched

        let dunedin = try #require(starred.first { $0.googleURL == "http://maps.google.com/?q=-45.874100,170.503600" })
        #expect(dunedin.coordinateSource == .exact && dunedin.needsName)

        let nameless = try #require(starred.first { $0.googleFeatureID == "0x6d6ddbdcac96c92d:0x621667788d2ee062" })
        #expect(nameless.needsName && nameless.coordinateSource == .approximate && nameless.geocodeQuery == nil)

        let whakatane = try Self.pin(result, "Whakatane Heads Lookout")
        #expect(whakatane.needsGeocoding && whakatane.geocodeQuery == "Whakatane Heads Lookout")

        let kiwi = try Self.pin(result, "Kiwi House")
        #expect(kiwi.coordinate == nil && kiwi.coordinateSource == nil) // [200.5, 95.25] ignored
        #expect(kiwi.geocodeQuery == "Kiwi House, Ōtorohanga, New Zealand")
    }

    @Test func `labelled places carry name and address but no link`() throws {
        let home = try Self.pin(Self.sample(), "Home")
        #expect(home.listNames == ["Labelled places"])
        #expect(home.address == "1 Example Road, Christchurch 8011, New Zealand")
        #expect(home.coordinateSource == .exact)
        #expect(home.googleURL == nil && home.savedAt == nil)
        #expect(home.stableKey.hasPrefix("name:home@"))
    }

    @Test func `older saved-list layouts: preamble, BOM, CRLF, four columns, links with coordinates`() throws {
        let result = try Self.sample()
        let chums = try Self.pin(result, "New Chums Beach")
        #expect(chums.listNames == ["Coromandel loop"])
        #expect(chums.note == "Walk over the headland,\nabout 30 min")
        #expect(chums.comment == "Go early, it fills up")
        #expect(chums.tags == ["Beach", "Walk"])
        #expect(try Self.pin(result, "Driving Creek Railway").comment == nil) // short row
        let hahei = try Self.pin(result, "Hahei Beach")
        #expect(hahei.coordinateSource == .approximate) // a map centre is not the place

        let victoria = try Self.pin(result, "Mount Victoria Lookout")
        #expect(victoria.coordinate == Coordinate(lat: -41.2963, lon: 174.7942) && victoria.coordinateSource == .exact)
        #expect(victoria.comment == "Views")
        #expect(victoria.googleFeatureID == nil) // 0x0:0x0 is a placeholder
        let tekapo = try Self.pin(result, "Lake Tekapo")
        #expect(tekapo.coordinateSource == .exact)

        let cidOnly = try #require(result.pins.first { $0.googleCID == "9999999999" })
        #expect(cidOnly.needsGeocoding && cidOnly.needsName && cidOnly.geocodeQuery == nil)
    }

    // MARK: - Other ways in

    @Test func `an unzipped folder imports exactly like the zip`() throws {
        let folder = try fixtureURL("Takeout/Takeout")
        let fromFolder = GoogleTakeout.importFiles(at: [folder])
        let fromZip = try Self.sample()
        #expect(fromFolder.pins == fromZip.pins)
        #expect(fromFolder.lists == fromZip.lists)
        let folderReasons = fromFolder.issues.map(\.reason.rawValue).sorted()
        let zipReasons = fromZip.issues.map(\.reason.rawValue).sorted()
        #expect(folderReasons == zipReasons)
        #expect(fromFolder.issues.allSatisfy { $0.file.hasPrefix("Takeout/") })
    }

    @Test func `the zip on disk and loose files picked one by one give the same pins`() throws {
        let fromDisk = try GoogleTakeout.importArchive(at: fixtureURL(ZipArchiveTests.sampleZip))
        #expect(fromDisk.pins == (try Self.sample()).pins)

        let picked = try [
            "Takeout/Takeout/Saved/Want to go.csv",
            "Takeout/Takeout/Saved/Favorite places.csv",
            "Takeout/Takeout/Maps (your places)/Saved Places.json",
        ].map(fixtureURL)
        let loose = GoogleTakeout.importFiles(at: picked)
        #expect(loose.lists.map(\.name) == ["Starred places", "Favorite places", "Want to go"])
        #expect(try Self.pin(loose, "Cathedral Cove").listNames == ["Starred places", "Favorite places", "Want to go"])
    }

    @Test func `single-file entry points`() throws {
        let csv = try fixtureData("Takeout/Takeout/Saved/Default list(1).csv")
        let list = GoogleTakeout.importList(csv: csv, fileName: "Default list(1).csv")
        #expect(list.lists == [TakeoutList(id: "Default list(1)", name: "Unnamed list 2", kind: .savedList, count: 1)])
        #expect(list.pins.first?.title == "Pūponga Farm Park")

        let json = try fixtureData("Takeout/Takeout/Maps/My labeled places/Labeled places.json")
        let labelled = GoogleTakeout.importPlaces(geoJSON: json, fileName: "Labeled places.json")
        #expect(labelled.lists.map(\.name) == ["Labelled places"])

        let sniffed = GoogleTakeout.importFile(try fixtureData(ZipArchiveTests.sampleZip), fileName: "export")
        #expect(sniffed.pins.count == 27)
        let sniffedCSV = GoogleTakeout.importFile(csv, fileName: "Default list(1)")
        #expect(sniffedCSV.pins.count == 1)
    }

    @Test func `a nested path prefix, a zip inside the zip and macOS junk change nothing`() throws {
        let archive = try ZipArchive(data: fixtureData(ZipArchiveTests.sampleZip))
        let files = try archive.entries.map { TestZip.File("takeout-20261215T010203Z-001/" + $0.name, data: try archive.data(for: $0)) }
        let junk = [
            TestZip.File("__MACOSX/Takeout/Saved/._Want to go.csv", "\u{0}\u{5}\u{16}\u{7}"),
            TestZip.File("Takeout/.DS_Store", "junk"),
        ]
        let prefixed = TestZip.build(files + junk)
        let result = try GoogleTakeout.importArchive(data: prefixed)
        #expect(result.pins == (try Self.sample()).pins)
        #expect(result.ignoredFileCount == 3)

        let outer = TestZip.build([TestZip.File("Downloads/takeout.zip", data: prefixed, deflate: false)])
        let nested = try GoogleTakeout.importArchive(data: outer)
        #expect(nested.pins == result.pins)
        #expect(nested.issues.allSatisfy { $0.file.hasPrefix("Downloads/takeout.zip/takeout-20261215T010203Z-001/") })

        // Only one level of nesting is opened.
        let twice = TestZip.build([TestZip.File("again.zip", data: outer, deflate: false)])
        #expect(try GoogleTakeout.importArchive(data: twice).pins.isEmpty)
    }

    @Test func `the parts of a split export merge into one import`() throws {
        let archive = try ZipArchive(data: fixtureData(ZipArchiveTests.sampleZip))
        let entries = try archive.entries.map { TestZip.File($0.name, data: try archive.data(for: $0)) }
        let first = TestZip.build(entries.filter { $0.name.contains("/Saved/") })
        let second = TestZip.build(entries.filter { !$0.name.contains("/Saved/") })
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sally-split-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("takeout-001.zip"), b = dir.appendingPathComponent("takeout-002.zip")
        try first.write(to: a)
        try second.write(to: b)
        let merged = GoogleTakeout.importFiles(at: [b, a])
        #expect(Set(merged.pins.map(\.stableKey)) == Set(try Self.sample().pins.map(\.stableKey)))
        #expect(merged.lists == (try Self.sample()).lists)
    }

    @Test func `older Saved Places json keys`() throws {
        let result = GoogleTakeout.importPlaces(geoJSON: try fixtureData("TakeoutLegacy/Saved Places.json"), fileName: "Saved Places.json")
        #expect(result.issues.isEmpty)
        let eat = try Self.pin(result, "Eat Streat")
        #expect(eat.address == "Tutanekai Street, Rotorua 3010, New Zealand")
        #expect(eat.countryCode == "NZ")
        #expect(eat.savedAt == iso("2017-05-06T07:08:09Z"))
        #expect(eat.coordinateSource == .exact)
        let parade = try Self.pin(result, "Marine Parade")
        #expect(parade.coordinate == Coordinate(lat: -39.4928, lon: 176.912)) // from Geo Coordinates
    }

    @Test func `localised folder, file and header names are found by content`() throws {
        let result = try GoogleTakeout.importArchive(data: fixtureData("takeout-localised-zip64.zip"))
        #expect(result.lists.map(\.name) == ["Starred places", "Möchte ich hin"])
        #expect(result.pins.count == 1) // the starred Mauao and the listed summit are one place
        let mauao = try Self.pin(result, "Mauao")
        #expect(mauao.listNames == ["Starred places", "Möchte ich hin"])
        #expect(result.issues.isEmpty)
    }

    @Test func `an archive with no saved places says so`() throws {
        let zip = TestZip.build([
            TestZip.File("Takeout/Fit/Daily activity.csv", "Date,Steps\n2026-12-01,12000\n"),
            TestZip.File("Takeout/Keep/note.json", "{\"title\":\"Shopping\"}"),
            TestZip.File("Takeout/Photos/IMG_0001.jpg", data: Data(repeating: 0xFF, count: 64)),
        ])
        let result = try GoogleTakeout.importArchive(data: zip)
        #expect(result.foundNoSavedPlaces && result.pins.isEmpty && result.lists.isEmpty)
        #expect(result.issues.map(\.reason) == [.fileNotRecognised, .fileNotRecognised])
        #expect(result.ignoredFileCount == 1)
    }

    @Test func `a broken archive throws, broken entries become issues`() throws {
        #expect(throws: TakeoutError.archive(.notAZipArchive)) { try GoogleTakeout.importArchive(data: Data("nope".utf8)) }

        var bad = TestZip.File("Takeout/Saved/Broken.csv", "Title,Note,URL,Tags,Comment\nA,,,,\n", deflate: false)
        bad.declaredSize = 999
        var huge = TestZip.File("Takeout/Saved/Huge.csv", "x")
        huge.declaredSize = 100 << 20
        let result = try GoogleTakeout.importArchive(data: TestZip.build([
            bad, huge, TestZip.File("Takeout/x.json", "{not json"),
        ]))
        #expect(result.issues.map(\.reason) == [.fileUnreadable, .fileTooLarge, .fileUnreadable])

        let missing = GoogleTakeout.importFiles(at: [URL(fileURLWithPath: "/nonexistent/Want to go.csv")])
        #expect(missing.issues.map(\.reason) == [.fileUnreadable])
    }

    // MARK: - Lists and rows

    @Test(arguments: [
        ("Want to go", "Want to go"),
        ("Favorite places", "Favorite places"),
        ("Default list", "Unnamed list"),
        ("Default list(1)", "Unnamed list 2"),
        ("Default list(12)", "Unnamed list 13"),
        ("Road trip(1)", "Road trip 2"),
        ("Road trip (2)", "Road trip (2)"), // the person's own name, kept
        ("(1)", "(1)"),
        ("", "Unnamed list"),
    ])
    func `list names from file names`(stem: String, name: String) {
        #expect(TakeoutImporter.listName(forStem: stem) == name)
    }

    @Test func `an empty list is still a list`() {
        let result = GoogleTakeout.importList(csv: Data("Title,Note,URL,Tags,Comment\n,,,,\n".utf8), fileName: "Empty.csv")
        #expect(result.lists == [TakeoutList(id: "Empty", name: "Empty", kind: .savedList, count: 0)])
        #expect(result.issues.isEmpty && !result.foundNoSavedPlaces)
    }

    @Test(arguments: [
        ("Place,Address,URL\nCafe,\"1 St\",https://www.google.com/maps/place/Cafe\n", "followed places"),
        ("Place,Feedback,URL\n", "personalisation feedback"),
        ("Date,Steps\n2026-12-01,100\n", "unrelated"),
        ("", "empty"),
    ])
    func `CSVs that are not saved lists are not recognised`(text: String, why: String) {
        let result = GoogleTakeout.importList(csv: Data(text.utf8), fileName: "Something.csv")
        #expect(result.pins.isEmpty && result.lists.isEmpty, "\(why)")
        #expect(result.issues.map(\.reason) == [.fileNotRecognised], "\(why)")
    }

    @Test func `HTML entities are left alone, because real exports do not contain them`() {
        let csv = "Title,Note,URL,Tags,Comment\nFish &amp; Chips,a &lt;b&gt;,,,\n"
        let pin = GoogleTakeout.importList(csv: Data(csv.utf8), fileName: "x.csv").pins.first
        #expect(pin?.title == "Fish &amp; Chips")
        #expect(pin?.note == "a &lt;b&gt;")
    }

    @Test func `titles are trimmed and collapsed, notes keep their lines`() {
        let csv = "Title,Note,URL,Tags,Comment\n\"  Ōhope \n Beach  \",\"  first\r\n\r\nsecond  \",,;; a ;;b;,\n"
        let pin = GoogleTakeout.importList(csv: Data(csv.utf8), fileName: "x.csv").pins.first
        #expect(pin?.title == "Ōhope Beach")
        #expect(pin?.note == "first\n\nsecond")
        #expect(pin?.tags == ["a", "b"])
    }

    @Test(arguments: [
        // (title, address, expected query)
        ("Te Papa", "55 Cable Street, Wellington", "Te Papa, 55 Cable Street, Wellington"),
        ("Raglan", "Raglan, New Zealand", "Raglan, New Zealand"),
        ("", "1 Example Road, Christchurch", "1 Example Road, Christchurch"),
        ("-41.2,174.7", nil, nil),
        ("https://goo.gl/maps/abc", nil, nil),
        ("  Hot   Pools  ", nil, "Hot Pools"),
        ("", nil, nil),
    ] as [(String, String?, String?)])
    func `geocode queries`(title: String, address: String?, expected: String?) {
        let pin = ImportedPin(title: title, listNames: ["x"], address: address)
        #expect(pin.geocodeQuery == expected)
    }

    @Test func `identity keys: cid first, then place id, then link, then name and position`() {
        let byCID = ImportedPin(title: "A", listNames: ["x"], googleURL: "https://www.google.com/maps/place/A", googleCID: "42", googlePlaceID: "ChIJabcdefghij")
        #expect(byCID.identityKeys == ["cid:42", "place:ChIJabcdefghij"])
        let byLink = ImportedPin(title: "A", listNames: ["x"], googleURL: "https://www.google.com/maps/place/A/@-41,174,10z")
        #expect(byLink.stableKey == "url:google.com/maps/place/a")
        let byName = ImportedPin(title: "Taupō Lakefront", listNames: ["x"], coordinate: Coordinate(lat: -38.68571, lon: 176.07021), coordinateSource: .exact)
        #expect(byName.stableKey == "name:taupo lakefront@-38.686,176.070")
        #expect(ImportedPin(title: "Somewhere", listNames: ["x"]).stableKey == "name:somewhere@-")
        #expect(ImportedPin(title: "x", listNames: ["x"], coordinateSource: .exact).coordinateSource == nil)
    }

    @Test func `two places with the same name but different ids stay apart`() {
        let csv = """
        Title,Note,URL,Tags,Comment
        Black Forest,,https://www.google.com/maps/place/Black+Forest/data=!4m2!3m1!1s0x4790f95196107395:0xd8f0505a5dee80be,,
        Black Forest,,https://www.google.com/maps/place/Black+Forest/data=!4m2!3m1!1s0x4790fb65cca0ae4b:0xf30bbdde17988ee2,,

        """
        let result = GoogleTakeout.importList(csv: Data(csv.utf8), fileName: "Germany.csv")
        #expect(result.pins.count == 2)
        #expect(result.issues.isEmpty)
    }

    // MARK: - Re-import

    @Test func `re-importing gives the same keys, and a grown export keeps the old ones`() throws {
        let first = try Self.sample()
        let again = try Self.sample()
        #expect(first.pins.map(\.stableKey) == again.pins.map(\.stableKey))

        var csv = try String(decoding: fixtureData("Takeout/Takeout/Saved/Want to go.csv"), as: UTF8.self)
        csv += "Ōkārito Lagoon,,https://www.google.com/maps/place/%C5%8Ck%C4%81rito+Lagoon/data=!4m2!3m1!1s0x\(String(s2LeafID(lat: -43.22, lon: 170.16), radix: 16)):0x1234,,\n"
        let grown = GoogleTakeout.importList(csv: Data(csv.utf8), fileName: "Want to go.csv")
        let original = GoogleTakeout.importList(csv: try fixtureData("Takeout/Takeout/Saved/Want to go.csv"), fileName: "Want to go.csv")
        #expect(Set(original.pins.map(\.stableKey)).isSubset(of: Set(grown.pins.map(\.stableKey))))
        #expect(grown.pins.count == original.pins.count + 1)
        #expect(grown.pins.last?.title == "Ōkārito Lagoon")
    }

    @Test func `merging a new import into stored pins updates instead of duplicating`() throws {
        let stored = GoogleTakeout.importList(csv: try fixtureData("Takeout/Takeout/Saved/Want to go.csv"), fileName: "Want to go.csv").pins
        let incoming = try Self.sample().pins
        let merged = GoogleTakeout.merged(stored + incoming)
        #expect(merged.count == incoming.count)
        let cove = try #require(merged.first { $0.title == "Cathedral Cove" })
        #expect(Set(cove.listNames) == ["Starred places", "Favorite places", "Want to go"])
        #expect(cove.coordinateSource == .exact) // the starred geometry upgraded the stored pin
        #expect(GoogleTakeout.merged(merged) == merged) // idempotent
    }

    @Test func `pins survive a JSON round trip`() throws {
        let pins = try Self.sample().pins
        let decoded = try JSONDecoder().decode([ImportedPin].self, from: JSONEncoder().encode(pins))
        #expect(decoded == pins)
    }

    // MARK: - Scale

    @Test func `5,000 rows parse in a fraction of a second`() throws {
        var csv = "Title,Note,URL,Tags,Comment\n,,,,\n"
        var rng = SplitMix64(seed: 5000)
        for i in 0..<5000 {
            let lat = Double.random(in: -47...(-34), using: &rng), lon = Double.random(in: 166...179, using: &rng)
            let hexA = String(s2LeafID(lat: lat, lon: lon), radix: 16)
            csv += "\"Place \(i), Aotearoa\",,https://www.google.com/maps/place/Place+\(i)/data=!4m2!3m1!1s0x\(hexA):0x\(String(i + 1, radix: 16)), NZ; Trip,\n"
        }
        let data = Data(csv.utf8)
        // Best of three, with a bound ten times the usual, so a busy machine (tests run in
        // parallel, other agents' builds at a load of 30 or more) cannot make it flaky; it
        // failed once at 1 s under that load. About 0.1 s in a release build and 0.3 s in a
        // debug build on an idle M-series Mac.
        let clock = ContinuousClock()
        var result = TakeoutImport()
        var best = Duration.seconds(60)
        for _ in 0..<3 {
            best = min(best, clock.measure { result = GoogleTakeout.importList(csv: data, fileName: "Big.csv") })
        }
        #expect(result.pins.count == 5000)
        #expect(result.pins.allSatisfy { $0.coordinateSource == .approximate })
        #expect(best < .seconds(3), "took \(best)")
    }
}

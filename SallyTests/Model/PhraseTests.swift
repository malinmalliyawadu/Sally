import SallyCore
import Testing
@testable import Sally

struct PhraseTests {
    @Test(arguments: [
        ("Free entry", "free entry"),
        ("Open 24 hours", "open 24 hours"),
        ("DOC", "DOC"),
        ("PAK'nSAVE", "PAK'nSAVE"),
        ("$5 per hour", "$5 per hour"),
    ])
    func `Only an ordinary leading word is lower-cased`(text: String, expected: String) {
        #expect(Phrase.lowercasedLead(text) == expected)
    }

    @Test func `Lists skip what is missing and keep names as given`() {
        #expect(Phrase.list(["Waterfall", nil, "", "Taupō"]) == "Waterfall, Taupō")
        #expect(Phrase.list([nil]) == "")
    }

    @Test func `A line always starts with a capital`() {
        #expect(Phrase.list(["about 3 km", "Want to go"]) == "About 3 km, Want to go")
        #expect(Phrase.list(["botanic garden", "1.5 km"]) == "Botanic garden, 1.5 km")
        #expect(Phrase.list(["DOC", "free"]) == "DOC, free")
    }

    @Test func `A camp's fee reads on mid-line, its place name does not`() {
        let camp = Place(
            id: "osm:camp", kind: .camp, name: "Huka-Aratiatia Amenity Area", lat: -38.65, lon: 176.1,
            camp: CampInfo(type: .freedom, fee: .free), source: .osm
        )
        #expect(camp.quietSubtitle() == "Freedom camping, free")
    }
}

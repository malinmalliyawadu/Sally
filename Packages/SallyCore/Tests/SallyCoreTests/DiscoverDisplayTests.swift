import Foundation
import Testing
@testable import SallyCore

@Suite("Discover display helpers")
struct DiscoverDisplayTests {
    private func walkPlace(_ walk: WalkInfo, name: String = "Track") -> Place {
        Place(id: "doc:x", kind: .walk, name: name, lat: -41, lon: 174, sight: SightInfo(notability: 40, walk: walk), source: .doc)
    }

    @Test(arguments: [
        (WalkInfo(minMinutes: 45, maxMinutes: 45, route: .returnTrip, difficulty: .easy), "45 min return, easy"),
        (WalkInfo(minMinutes: 90, maxMinutes: 90, route: .oneWay, difficulty: .intermediate), "1 h 30 min one way, intermediate"),
        (WalkInfo(minMinutes: 120, maxMinutes: 180, difficulty: .advanced), "2-3 h, advanced"),
        (WalkInfo(minMinutes: 40, maxMinutes: 60, route: .loop), "40 min to 1 h loop"),
        (WalkInfo(minMinutes: 20, maxMinutes: 30), "20-30 min"),
        (WalkInfo(minDays: 3, maxDays: 4, route: .oneWay, difficulty: .intermediate, maxDifficulty: .expert), "3-4 days one way, intermediate to expert"),
        (WalkInfo(minDays: 1, maxDays: 1), "1 day"),
        (WalkInfo(durationText: "1 hr return to lookout", difficulty: .easiest), "1 hr return to lookout, easiest"),
        (WalkInfo(route: .loop, difficulty: .easy), "Loop, easy"),
        (WalkInfo(difficulty: .expert), "Expert"),
    ])
    func `walk summaries read naturally`(walk: WalkInfo, expected: String) {
        #expect(walk.summary == expected)
    }

    @Test func `a walk with nothing known has no summary`() {
        #expect(WalkInfo().summary == nil)
        #expect(WalkInfo().durationSummary == nil)
        #expect(WalkInfo().difficultyText == nil)
        #expect(WalkInfo().distanceText == nil)
    }

    @Test func `walk subtitles and facts`() {
        let short = walkPlace(WalkInfo(type: .shortWalk, minMinutes: 45, maxMinutes: 45, route: .returnTrip, distanceMeters: 1_900, difficulty: .easy, dogs: .onLeash))
        #expect(short.subtitle == "Short walk - 45 min return, easy")
        #expect(short.sightFacts == ["Short walk", "45 min", "Return", "1.9 km", "Easy", "Dogs on a leash"])
        let great = walkPlace(WalkInfo(type: .greatWalk, minDays: 2, maxDays: 4, route: .oneWay, distanceMeters: 31_400, difficulty: .intermediate, maxDifficulty: .expert, dogs: .no))
        #expect(great.subtitle == "Great Walk - 2-4 days one way, intermediate to expert")
        #expect(great.sightFacts == ["Great Walk", "2-4 days", "One way", "31 km", "Intermediate to expert", "No dogs"])
        let bare = Place(id: "osm:r1", kind: .walk, name: "Track", lat: -41, lon: 174, source: .osm)
        #expect(bare.subtitle == "Walk")
        #expect(bare.sightFacts.isEmpty)
        #expect(bare.notability == 0)
    }

    @Test func `other discovery subtitles use the category, then the locality`() {
        let lighthouse = Place(id: "osm:n1", kind: .sight, name: "Cape Reinga Lighthouse", lat: -34.4, lon: 172.7, locality: "Cape Reinga", sight: SightInfo(notability: 70, category: "Lighthouse"), source: .osm)
        #expect(lighthouse.subtitle == "Lighthouse - Cape Reinga")
        let falls = Place(id: "osm:n2", kind: .waterfall, name: "Huka Falls", lat: -38.6, lon: 176.1, locality: "Taupō", sight: SightInfo(notability: 90, heightMeters: 11, fee: .free), source: .osm)
        #expect(falls.subtitle == "Waterfall - Taupō")
        #expect(falls.sightFacts == ["11 m drop", "Free entry"])
        #expect(falls.symbolName == "water.waves")
        #expect(falls.campAdvisory == nil)
        #expect(!falls.isMembersOnly)
    }

    @Test func `wikipedia and wikidata links`() {
        let info = SightInfo(notability: 90, wikipedia: "en:Church of the Good Shepherd, Lake Tekapo", wikidata: "Q31359665")
        #expect(info.wikipediaURL?.absoluteString == "https://en.wikipedia.org/wiki/Church_of_the_Good_Shepherd,_Lake_Tekapo")
        #expect(info.wikidataURL?.absoluteString == "https://www.wikidata.org/wiki/Q31359665")
        let macron = SightInfo(notability: 50, wikipedia: "en:Taupō")
        #expect(macron.wikipediaURL?.absoluteString == "https://en.wikipedia.org/wiki/Taup%C5%8D")
        let slash = SightInfo(notability: 50, wikipedia: "en:AC/DC?")
        #expect(slash.wikipediaURL?.absoluteString == "https://en.wikipedia.org/wiki/AC%2FDC%3F")
        #expect(SightInfo(notability: 1, wikipedia: "Huka Falls").wikipediaURL == nil)
        #expect(SightInfo(notability: 1).wikipediaURL == nil)
        #expect(SightInfo(notability: 1).wikidataURL == nil)
    }

    @Test func `grades order from easiest to expert`() {
        #expect(WalkDifficulty.allCases.sorted() == WalkDifficulty.allCases)
        #expect(WalkDifficulty.easy < .advanced)
        #expect(!(WalkDifficulty.expert < .expert))
    }

    @Test(arguments: [
        (CampInfo(type: .freedom, fee: .free), "Free"),
        (CampInfo(type: .doc, fee: .paid, costText: "$15 per night"), "DOC, $15"),
        (CampInfo(type: .doc, fee: .paid, costText: "Adult $10.50, child $5"), "DOC, $10.50"),
        (CampInfo(type: .doc, fee: .free), "DOC, free"),
        (CampInfo(type: .doc, fee: .paid), "DOC"),
        (CampInfo(type: .holidayPark, fee: .paid), "Holiday park"),
        (CampInfo(type: .holidayPark, fee: .paid, costText: "From $45 a night"), "Holiday park, $45"),
        (CampInfo(type: .nzmca, fee: .unknown), "NZMCA, members"),
        (CampInfo(type: .nzmca, fee: .paid, costText: "$10"), "NZMCA, members"),
        (CampInfo(type: .other, fee: .unknown), "Campsite"),
        (CampInfo(type: .other, fee: .paid, costText: "$20 per vehicle"), "$20"),
    ])
    func `camp cost and type in a few words`(camp: CampInfo, expected: String) {
        #expect(camp.shortCostAndType == expected)
    }
}

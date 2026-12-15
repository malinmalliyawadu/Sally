import Foundation
import Testing
@testable import SallyCore

@Suite("Google Maps links")
struct GoogleMapsURLTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var url: String
        var featureID: String? = nil
        var cid: String? = nil
        var placeID: String? = nil
        var exact: (Double, Double)? = nil
        /// Expected approximate point and how close it must be, in metres.
        var approximate: (Double, Double, Double)? = nil
        var placeName: String? = nil
        var queryText: String? = nil
        var testDescription: String { url }
    }

    // Shapes from real exports (2026-12-15), with invented places; then shapes from sharing.
    static let cases: [Case] = [
        Case(
            url: "https://www.google.com/maps/place/Cathedral+Cove/data=!4m2!3m1!1s0x6d724319b99b2921:0x4f64e6265b3c4924",
            featureID: "0x6d724319b99b2921:0x4f64e6265b3c4924", cid: "5720950479081195812",
            approximate: (-36.8277, 175.7905, 1), placeName: "Cathedral Cove"
        ),
        Case(
            url: "https://www.google.com/maps/place//data=!4m2!3m1!1s0x6d6aff06f3bba71d:0x4325320383571c83",
            featureID: "0x6d6aff06f3bba71d:0x4325320383571c83", cid: "4838328365349280899",
            approximate: (-39.2817, 175.5685, 1)
        ),
        Case(
            url: "https://www.google.com/maps/place/Taup%C5%8D+Hot+Springs/data=!4m2!3m1!1s0x6d6bfa7a7efe3a31:0x514597e18871edcf",
            featureID: "0x6d6bfa7a7efe3a31:0x514597e18871edcf", cid: "5856253885377801679",
            approximate: (-38.7036, 176.1012, 1), placeName: "Taupō Hot Springs"
        ),
        Case(url: "https://www.google.com/maps/search/-36.891500,175.810100", exact: (-36.8915, 175.8101)),
        Case(url: "https://www.google.com/maps/search/-43.735112,+170.096220", exact: (-43.735112, 170.09622)),
        Case(url: "http://maps.google.com/?cid=7429311298513442391", cid: "7429311298513442391"),
        Case(
            url: "http://maps.google.com/?q=Lyall+Bay+Beach,+Wellington+6022,+New+Zealand&ftid=0x6d38af9e3b0ff69f:0x5b4c9b7a3fa705ed",
            featureID: "0x6d38af9e3b0ff69f:0x5b4c9b7a3fa705ed", cid: "6578804105037678061",
            approximate: (-41.3080, 174.8143, 1), queryText: "Lyall Bay Beach, Wellington 6022, New Zealand"
        ),
        Case(url: "http://maps.google.com/?q=-45.874100,170.503600", exact: (-45.8741, 170.5036)),
        Case(
            url: "http://maps.google.com/?q&ftid=0x6d6ddbdcac96c92d:0x621667788d2ee062",
            featureID: "0x6d6ddbdcac96c92d:0x621667788d2ee062", cid: "7067950432666968162",
            approximate: (-37.6878, 176.1651, 1)
        ),
        Case(url: "http://maps.google.com/?q=Whakatane+Heads+Lookout", queryText: "Whakatane Heads Lookout"),
        // Shapes Google Maps produces when sharing or browsing.
        Case(
            url: "https://www.google.com/maps/place/Mount+Victoria+Lookout/@-41.2963,174.7942,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d-41.296300!4d174.794200",
            exact: (-41.2963, 174.7942), approximate: (-41.2963, 174.7942, 1), // the viewport, unused when exact
            placeName: "Mount Victoria Lookout"
        ),
        Case(
            url: "https://www.google.com/maps/place/Hahei+Beach/@-36.8411,175.8019,15z",
            approximate: (-36.8411, 175.8019, 1), placeName: "Hahei Beach"
        ),
        Case(url: "https://maps.google.com/maps?q=-44.0047,170.4771&z=14", exact: (-44.0047, 170.4771)),
        Case(url: "https://maps.google.com/maps?ll=-41.1,174.9&z=10", exact: (-41.1, 174.9)),
        Case(url: "https://www.google.com/maps?q=loc:-41.2,174.7", exact: (-41.2, 174.7)),
        Case(url: "https://www.google.com/maps/dir/?api=1&destination=-41.29%2C174.78", exact: (-41.29, 174.78)),
        Case(
            url: "https://www.google.com/maps/search/?api=1&query=Te+Papa&query_place_id=ChIJfxXkh9GvOG0RVm4SXpXlvIY",
            placeID: "ChIJfxXkh9GvOG0RVm4SXpXlvIY", queryText: "Te Papa"
        ),
        Case(url: "https://www.google.com/maps/place/Somewhere/@0,0,10z", placeName: "Somewhere"), // 0,0 is unknown
        Case(url: "https://www.google.com/maps/search/95.5,200.1"),                               // out of range
        Case(url: "https://www.google.com"),
        Case(url: ""),
        Case(url: "not a link at all ::: %%%"),
    ]

    @Test(arguments: cases)
    func `reads ids, coordinates and names`(c: Case) {
        let link = GoogleMapsURL(c.url)
        #expect(link.original == c.url)
        #expect(link.featureID == c.featureID)
        #expect(link.cid == c.cid)
        #expect(link.placeID == c.placeID)
        #expect(link.placeName == c.placeName)
        #expect(link.queryText == c.queryText)
        if let (lat, lon) = c.exact {
            #expect(link.exactCoordinate.map { abs($0.lat - lat) < 1e-9 && abs($0.lon - lon) < 1e-9 } == true)
        } else {
            #expect(link.exactCoordinate == nil)
        }
        if let (lat, lon, metres) = c.approximate {
            let point = link.approximateCoordinate
            #expect(point.map { Geo.distance($0, Coordinate(lat: lat, lon: lon)) < metres } == true)
        } else {
            #expect(link.approximateCoordinate == nil)
        }
    }

    @Test func `the cid derived from a feature id equals the cid in a cid link`() {
        let csvLink = GoogleMapsURL("https://www.google.com/maps/place/X/data=!4m2!3m1!1s0x6d38afd44bc8ee23:0x671a2f1fd2c58257")
        #expect(csvLink.cid == String(UInt64(0x671a2f1fd2c58257)))
    }

    @Test(arguments: [
        ("https://www.google.com/maps/place/Te+Papa/@-41.29,174.78,17z", "http://maps.google.com/maps/place/te%20papa"),
        ("https://www.google.com/maps/search/-36.891500,175.810100", "https://google.com/maps/search/-36.891500,175.810100"),
        ("http://maps.google.com/?q=Raglan&hl=en&entry=ttu", "https://www.google.com/maps?q=raglan&authuser=0"),
    ])
    func `normalised keys ignore scheme, host spelling, viewport, tracking and case`(a: String, b: String) {
        #expect(GoogleMapsURL(a).normalisedKey != nil)
        #expect(GoogleMapsURL(a).normalisedKey == GoogleMapsURL(b).normalisedKey)
    }

    @Test(arguments: ["https://www.google.com", "https://www.google.com/maps", "", "   "])
    func `links that name nothing have no key`(url: String) {
        #expect(GoogleMapsURL(url).normalisedKey == nil)
    }
}

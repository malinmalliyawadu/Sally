import Foundation
import SallyCore
import Testing
@testable import Sally

/// Google Places photos: the requests Sally sends and how she reads the replies. The fixtures
/// are shaped like Places API (New) responses, with made-up ids and names.
struct GooglePlacesTests {
    func photo(_ name: String, _ width: Int, _ height: Int) -> GooglePhotoRef {
        GooglePhotoRef(name: name, width: width, height: height, author: "", authorURL: nil, mapsURL: nil)
    }

    @Test func `A search asks for the place by name inside a box about 3 km round Sally's point`() throws {
        let body = GooglePlacesWire.searchBody(name: "Huka Falls", at: Coordinate(lat: -38.65, lon: 176.09))
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["textQuery"] as? String == "Huka Falls")
        #expect(json["pageSize"] as? Int == 1)
        let rectangle = try #require((json["locationRestriction"] as? [String: Any])?["rectangle"] as? [String: [String: Double]])
        let low = try #require(rectangle["low"]), high = try #require(rectangle["high"])
        #expect(abs(low["latitude"]! - -38.677) < 0.0001)
        #expect(abs(high["longitude"]! - 176.125) < 0.0001)
        #expect(low["latitude"]! < high["latitude"]!)
    }

    @Test func `The first place found is the one, and none found is nil`() {
        let found = Data(#"{"places":[{"id":"ChIJ-first"},{"id":"ChIJ-second"}]}"#.utf8)
        #expect(GooglePlacesWire.firstPlaceID(from: found) == "ChIJ-first")
        #expect(GooglePlacesWire.firstPlaceID(from: Data("{}".utf8)) == nil)
        #expect(GooglePlacesWire.firstPlaceID(from: Data("not json".utf8)) == nil)
    }

    @Test func `A photo keeps its size, its author and its link on Google Maps`() throws {
        let reply = Data("""
        {"photos":[{"name":"places/ChIJ-x/photos/AbC","widthPx":4032,"heightPx":3024,
          "authorAttributions":[{"displayName":"A Walker","uri":"https://maps.google.com/maps/contrib/1","photoUri":"https://example.invalid/a.jpg"}],
          "googleMapsUri":"https://www.google.com/maps/place//data=!3m4!1e2"}]}
        """.utf8)
        let photos = GooglePlacesWire.photos(from: reply)
        let first = try #require(photos.first)
        #expect(first.name == "places/ChIJ-x/photos/AbC")
        #expect(first.width == 4032 && first.height == 3024)
        #expect(first.author == "A Walker")
        #expect(first.authorURL?.host() == "maps.google.com")
        #expect(first.mapsURL != nil)
        #expect(GooglePlacesWire.photos(from: Data("{}".utf8)).isEmpty)
    }

    @Test func `The pick is the first big landscape photo, else the first big one, else none`() {
        let portrait = photo("p", 1200, 1800)
        let small = photo("s", 600, 400)
        let wide = photo("w", 4000, 1500)
        let landscape = photo("l", 2400, 1600)
        #expect(GooglePlacesWire.pick([small, portrait, wide, landscape]) == landscape)
        #expect(GooglePlacesWire.pick([small, portrait]) == portrait)
        #expect(GooglePlacesWire.pick([small]) == nil)
        #expect(GooglePlacesWire.pick([]) == nil)
    }

    @Test func `The gallery leads with the pick, then the other big ones in Google's order`() {
        let portrait = photo("p", 1200, 1800)
        let small = photo("s", 600, 400)
        let landscape = photo("l", 2400, 1600)
        let square = photo("q", 1000, 1000)
        #expect(GooglePlacesWire.ordered([small, portrait, landscape, square]) == [landscape, portrait, square])
        #expect(GooglePlacesWire.ordered([small]).isEmpty)
    }

    @Test func `The media reply gives the address of the picture`() {
        let reply = Data(#"{"name":"places/x/photos/y/media","photoUri":"https://lh3.googleusercontent.com/abc=s1920"}"#.utf8)
        #expect(GooglePlacesWire.photoURI(from: reply)?.host() == "lh3.googleusercontent.com")
    }

    @Test func `Place ids are kept on disk, and a place Google did not know is asked again after 30 days`() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "GooglePlaceIDs-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = GooglePlaceIDs(url: url)
        await store.remember("osm:n1", googleID: "ChIJ-one", now: now)
        await store.remember("osm:n2", googleID: nil, now: now)

        let reopened = GooglePlaceIDs(url: url)
        #expect(await reopened.lookup("osm:n1", now: now)?.googleID == "ChIJ-one")
        #expect(await reopened.lookup("osm:n2", now: now.addingTimeInterval(29 * 24 * 3600)) != nil)
        #expect(await reopened.lookup("osm:n2", now: now.addingTimeInterval(31 * 24 * 3600)) == nil)
        #expect(await reopened.lookup("osm:n1", now: now.addingTimeInterval(400 * 24 * 3600))?.googleID == "ChIJ-one")
        #expect(await reopened.lookup("osm:n3", now: now) == nil)
    }

    @Test func `Without a key Google is off`() {
        #expect(!GooglePlaces(key: nil).isEnabled)
        #expect(!GooglePlaces(key: "").isEnabled)
        #expect(!GooglePlaces(key: "$(GOOGLE_PLACES_API_KEY)").isEnabled)
        #expect(GooglePlaces(key: "AIza-test").isEnabled)
    }

    @Test func `A photo decodes at the size its frame needs, never more than the file holds`() {
        // A 1920 by 1280 photo filling a 440 by 526 pt header at 3x: height-bound.
        #expect(PhotoCatalog.pixelsToFill(width: 1920, height: 1280, size: CGSize(width: 440, height: 526), scale: 3) == 1920)
        // The same photo in a 52 pt tile.
        #expect(PhotoCatalog.pixelsToFill(width: 1920, height: 1280, size: CGSize(width: 52, height: 52), scale: 3) == 240)
        #expect(PhotoCatalog.pixelsToFill(width: 1920, height: 1280, size: .zero, scale: 3) == 0)
    }
}

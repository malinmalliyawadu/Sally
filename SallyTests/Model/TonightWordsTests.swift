import Foundation
import SallyCore
import Testing
@testable import Sally

/// Tonight in words, shared by the phone's Tonight card and CarPlay.
struct TonightWordsTests {
    let sunset = ISO8601DateFormatter().date(from: "2026-12-15T07:47:00Z")!
    var sun: SunTimes {
        SunTimes(sunrise: sunset.addingTimeInterval(-15 * 3600), sunset: sunset, dusk: sunset.addingTimeInterval(30 * 60))
    }

    @Test func `Before sunset it counts down to dark and names the sunset`() {
        let words = TonightWords(sun, now: sunset.addingTimeInterval(-90 * 60))
        #expect(words.headline == "Dark in \(Format.span(minutes: 120))")
        #expect(words.subline == "Sunset \(Format.time(sunset))")
        #expect(words.symbol == "sun.horizon.fill")
    }

    @Test func `Between sunset and dusk the sun is down`() {
        let words = TonightWords(sun, now: sunset.addingTimeInterval(10 * 60))
        #expect(words.headline == "Dark in \(Format.span(minutes: 20))")
        #expect(words.subline == "Sun is down, dark by \(Format.time(sun.dusk))")
    }

    @Test func `After dusk it is dark and points at tomorrow`() {
        let words = TonightWords(sun, now: sun.dusk.addingTimeInterval(60))
        #expect(words.headline == "Dark now")
        #expect(words.subline.hasPrefix("Sunrise tomorrow around"))
    }

    @Test func `Before sunrise it waits for light`() {
        let words = TonightWords(sun, now: sun.sunrise.addingTimeInterval(-60))
        #expect(words.headline == "Light at \(Format.time(sun.sunrise))")
    }
}

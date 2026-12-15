import Foundation
import SallyCore

/// Tonight in words, shared by the phone's Tonight card and CarPlay's Tonight row so both
/// always say the same thing: a headline ("Dark in 1 h 38 min"), a line under it ("Sunset
/// 8:47 pm") and a pictogram for the moment.
///
/// App-side for now; it belongs in SallyCore's `Format` beside `Format.span` once that
/// package is free to change.
nonisolated struct TonightWords: Hashable, Sendable {
    let headline: String
    let subline: String
    let symbol: String

    init(_ sun: SunTimes, now: Date) {
        if now < sun.sunrise {
            headline = "Light at \(Format.time(sun.sunrise))"
            subline = "Sunrise \(Format.time(sun.sunrise))"
            symbol = "moon.stars.fill"
        } else if now < sun.dusk {
            let minutes = Int((sun.dusk.timeIntervalSince(now) / 60).rounded())
            headline = "Dark in \(Format.span(minutes: minutes))"
            if now < sun.sunset {
                subline = "Sunset \(Format.time(sun.sunset))"
                symbol = "sun.horizon.fill"
            } else {
                subline = "Sun is down, dark by \(Format.time(sun.dusk))"
                symbol = "sunset.fill"
            }
        } else {
            headline = "Dark now"
            subline = "Sunrise tomorrow around \(Format.time(sun.sunrise.addingTimeInterval(86_400)))"
            symbol = "moon.stars.fill"
        }
    }
}

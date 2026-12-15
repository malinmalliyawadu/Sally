import Foundation
@testable import SallyCore

/// Deterministic generator so randomised tests are reproducible and never flaky.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// An instant given as New Zealand wall-clock time.
func nz(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    var c = DateComponents()
    c.year = year; c.month = month; c.day = day; c.hour = hour; c.minute = minute
    guard let date = Calendar.newZealand.date(from: c) else {
        preconditionFailure("invalid test date \(year)-\(month)-\(day) \(hour):\(minute)")
    }
    return date
}

/// An instant given as an ISO 8601 string with offset, for unambiguous times around
/// daylight saving changes.
func iso(_ s: String) -> Date {
    guard let date = ISO8601DateFormatter().date(from: s) else { preconditionFailure("bad ISO date \(s)") }
    return date
}

func makePlace(
    _ id: String, _ kind: PlaceKind, lat: Double, lon: Double, name: String? = nil, brand: String? = nil,
    hours: String? = nil, camp: CampInfo? = nil, fuel: FuelInfo? = nil, gym: GymInfo? = nil,
    locality: String? = nil
) -> Place {
    Place(
        id: id, kind: kind, name: name ?? id, brand: brand, lat: lat, lon: lon, locality: locality,
        hours: hours, camp: camp, fuel: fuel, gym: gym, source: .osm
    )
}

/// Compact rendering of a week for table-driven assertions: one entry per day, Monday first.
/// "07:00-21:00", "06:00-10:00,16:00-20:00", "off", "?" (unknown), "08:00+" (open ended),
/// "18:00-26:00" (past midnight).
func describe(_ week: [DayHours]?) -> [String]? {
    week?.map { day in
        if day.isUnknown { return "?" }
        if day.spans.isEmpty { return "off" }
        return day.spans.enumerated().map { i, span in
            let start = hhmm(span.lowerBound)
            if day.openEnded && i == day.spans.count - 1 { return "\(start)+" }
            return "\(start)-\(hhmm(span.upperBound))"
        }.joined(separator: ",")
    }
}

private func hhmm(_ minutes: Int) -> String {
    let h = minutes / 60, m = minutes % 60
    return (h < 10 ? "0" : "") + "\(h):" + (m < 10 ? "0" : "") + "\(m)"
}

/// Loads a file from the test bundle's Fixtures folder.
func fixtureURL(_ name: String) throws -> URL {
    guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures") else {
        throw FixtureError.missing(name)
    }
    return url
}

enum FixtureError: Error { case missing(String) }

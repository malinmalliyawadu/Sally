import Foundation
import SallyCore
import UIKit

/// Words and figures for diesel prices and fill-ups. Every logged price carries its age,
/// because Sally has no live prices and must never look as if it does.
nonisolated enum DieselFormat {
    /// "189.9"
    static func cents(_ centsPerLitre: Double) -> String {
        centsPerLitre.formatted(.number.precision(.fractionLength(1)).grouping(.never))
    }

    /// "189.9c"
    static func price(_ centsPerLitre: Double) -> String {
        "\(cents(centsPerLitre))c"
    }

    /// "$121.62"
    static func dollars(_ amount: Double) -> String {
        "$" + amount.formatted(.number.precision(.fractionLength(2)))
    }

    /// "62.4 L"
    static func litres(_ litres: Double) -> String {
        "\(litres.formatted(.number.precision(.fractionLength(0...1)))) L"
    }

    /// "84,210 km"
    static func odometer(_ km: Int) -> String {
        "\(km.formatted()) km"
    }

    /// "11.8 L/100 km"
    static func economy(_ litresPer100: Double) -> String {
        "\(litresPer100.formatted(.number.precision(.fractionLength(1)))) L/100 km"
    }

    /// "just now", "25 min ago", "2 days ago".
    static func age(_ date: Date, now: Date) -> String {
        let text = Format.relative(date, to: now)
        return text == "now" ? "just now" : text
    }

    /// "189.9c, logged 2 days ago": a logged price as it appears in lists.
    static func logged(_ centsPerLitre: Double, at date: Date, now: Date) -> String {
        "\(price(centsPerLitre)), logged \(age(date, now: now))"
    }

    /// "Mon 14 Dec", or "Mon 14 Dec 2025" outside the current year.
    static func day(_ date: Date, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_NZ")
        formatter.timeZone = Calendar.newZealand.timeZone
        let sameYear = Calendar.newZealand.isDate(date, equalTo: now, toGranularity: .year)
        formatter.dateFormat = sameYear ? "EEE d MMM" : "EEE d MMM yyyy"
        return formatter.string(from: date)
    }

    /// A price Malin typed, or nil when it is not a usable number.
    static func parse(_ text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// Prices Sally accepts at all, in cents per litre.
    static let acceptedRange: ClosedRange<Double> = 50...500
    /// Prices that look normal for NZ diesel; outside this Sally asks Malin to check.
    static let usualRange: ClosedRange<Double> = 120...320
    /// After this long a logged price is called out as old.
    static let staleAfter: TimeInterval = 7 * 24 * 3600
}

/// The one-tap handoff to Gaspy, the crowd-sourced NZ fuel price app. Sally only ever opens
/// the app or its website; it never fetches anything from Gaspy.
///
/// Gaspy publishes no deep links and no apple-app-site-association file (checked 2026-12-15),
/// so Sally tries its custom scheme `gaspy://` (declared in `LSApplicationQueriesSchemes`)
/// and otherwise opens www.gaspy.nz in Safari.
enum Gaspy {
    static let appURL = URL(string: "gaspy://")!
    static let webURL = URL(string: "https://www.gaspy.nz")!

    static func open() {
        let application = UIApplication.shared
        if application.canOpenURL(appURL) {
            application.open(appURL) { opened in
                if !opened { application.open(webURL) }
            }
        } else {
            application.open(webURL)
        }
    }
}

/// What the diesel log works out from the fill-ups.
nonisolated struct FillUpStats: Equatable, Sendable {
    /// Total paid over total litres, in cents per litre. Nil with no fill-ups.
    var averageCentsPerLitre: Double?
    var totalLitres: Double = 0
    var totalCost: Double = 0
    var count = 0
    /// Litres per 100 km between the first and last odometer readings, counting every litre
    /// put in after the first reading. Nil until two fill-ups have readings.
    var litresPer100Km: Double?
    /// Kilometres between the first and last readings.
    var kilometres: Int?

    init(_ fillUps: [FillUpSnapshot]) {
        count = fillUps.count
        totalLitres = fillUps.reduce(0) { $0 + $1.litres }
        totalCost = fillUps.reduce(0) { $0 + $1.totalCost }
        averageCentsPerLitre = totalLitres > 0 ? totalCost / totalLitres * 100 : nil

        // Full-tank method: fuel used between two readings is everything bought after the
        // first reading up to and including the last.
        let byDate = fillUps.sorted { $0.date < $1.date }
        let readings = byDate.enumerated().filter { $0.element.odometerKm != nil }
        guard let first = readings.first, let last = readings.last, first.offset != last.offset,
              let startKm = first.element.odometerKm, let endKm = last.element.odometerKm, endKm > startKm
        else { return }
        let used = byDate[(first.offset + 1)...last.offset].reduce(0) { $0 + $1.litres }
        kilometres = endKm - startKm
        litresPer100Km = used / Double(endKm - startKm) * 100
    }
}

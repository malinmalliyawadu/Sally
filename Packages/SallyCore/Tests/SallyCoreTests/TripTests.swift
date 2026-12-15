import Foundation
import Testing
@testable import SallyCore

// Every time here is New Zealand wall-clock time (`nz(...)`) or an ISO 8601 instant with its
// offset (`iso(...)`) around the daylight saving changes on 2026-09-27 and 2027-04-04.

private let taupo = Coordinate(lat: -38.6857, lon: 176.0702)
private let napier = Coordinate(lat: -39.4928, lon: 176.9120)
private let wellington = Coordinate(lat: -41.2865, lon: 174.7762)
private let picton = Coordinate(lat: -41.2906, lon: 174.0010)

/// A point `meters` north of `base`.
private func north(_ base: Coordinate, _ meters: Double) -> Coordinate {
    Coordinate(lat: base.lat + meters / 111_195, lon: base.lon)
}

private func visit(
    _ id: String, _ at: Coordinate, _ arrival: Date?, _ departure: Date?, accuracy: Double = 50
) -> TripVisitSample {
    TripVisitSample(id: id, coordinate: at, accuracy: accuracy, arrival: arrival, departure: departure)
}

/// A visit at Taupō.
private func visit(_ id: String, _ arrival: Date?, _ departure: Date?, accuracy: Double = 50) -> TripVisitSample {
    visit(id, taupo, arrival, departure, accuracy: accuracy)
}

private func day(_ y: Int, _ m: Int, _ d: Int) -> TripDay { TripDay(year: y, month: m, day: d) }

private let later = nz(2027, 6, 1)

/// Seconds as hours, rounded to the minute: instants carry floating point noise.
private func hours(_ seconds: TimeInterval?) -> Double? {
    seconds.map { ($0 / 60).rounded() / 60 }
}

@Suite("Trip days and night windows")
struct TripDayTests {
    @Test func `Days count from 1970 and round-trip through the calendar`() {
        #expect(day(1970, 1, 1).index == 0)
        #expect(day(2000, 3, 1).index == 11_017)
        var date = nz(2024, 1, 1)
        for _ in 0..<1200 {
            let d = TripDay(containing: date, calendar: .newZealand)
            let parts = Calendar.newZealand.dateComponents([.year, .month, .day], from: date)
            #expect(d.year == parts.year && d.month == parts.month && d.day == parts.day)
            #expect(TripDay(year: d.year, month: d.month, day: d.day) == d)
            date = Calendar.newZealand.date(byAdding: .day, value: 1, to: date)!
        }
        #expect(day(2026, 12, 15).description == "2026-12-15")
        #expect(day(2027, 1, 1) - day(2026, 12, 31) == 1)
    }

    @Test func `A night runs 9 pm to 7 am, 9 hours when the clocks go forward and 11 when they go back`() {
        let rules = TripRules.standard
        let ordinary = rules.window(day(2026, 12, 15))
        #expect(ordinary.start == nz(2026, 12, 15, 21))
        #expect(ordinary.end == nz(2026, 12, 16, 7))
        #expect(ordinary.end.timeIntervalSince(ordinary.start) == 10 * 3600)
        let forward = rules.window(day(2026, 9, 26))
        #expect(forward.start == iso("2026-09-26T21:00:00+12:00"))
        #expect(forward.end == iso("2026-09-27T07:00:00+13:00"))
        #expect(forward.end.timeIntervalSince(forward.start) == 9 * 3600)
        let back = rules.window(day(2027, 4, 3))
        #expect(back.start == iso("2027-04-03T21:00:00+13:00"))
        #expect(back.end == iso("2027-04-04T07:00:00+12:00"))
        #expect(back.end.timeIntervalSince(back.start) == 11 * 3600)
    }

    @Test func `Before 7 am belongs to the night before`() {
        let rules = TripRules.standard
        #expect(rules.night(containing: nz(2026, 12, 16, 2)) == day(2026, 12, 15))
        #expect(rules.night(containing: nz(2026, 12, 16, 6, 59)) == day(2026, 12, 15))
        #expect(rules.night(containing: nz(2026, 12, 16, 7)) == day(2026, 12, 16))
        #expect(rules.night(containing: nz(2026, 12, 16, 23)) == day(2026, 12, 16))
    }
}

@Suite("Trip nights")
struct TripNightTests {
    func nights(_ visits: [TripVisitSample], now: Date = later, ended: Date? = nil, homes: [Coordinate] = []) -> [TripNight] {
        TripNights.analyse(visits, now: now, recordingEnded: ended, homes: homes).nights
    }

    @Test func `An evening arrival and a morning departure is one night, named by its evening`() {
        let result = nights([visit("a", nz(2026, 12, 14, 18), nz(2026, 12, 15, 9))])
        #expect(result.map(\.day) == [day(2026, 12, 14)])
        #expect(hours(result.first?.seconds) == 10)
        #expect(result.first?.arrival == nz(2026, 12, 14, 18))
    }

    @Test func `Arriving at 2 am and sleeping in counts for the night before`() {
        let result = nights([visit("a", nz(2026, 12, 15, 2), nz(2026, 12, 15, 10))])
        #expect(result.map(\.day) == [day(2026, 12, 14)])
        #expect(hours(result.first?.seconds) == 5)
    }

    @Test func `Leaving at 5 am still counts the night`() {
        let result = nights([visit("a", nz(2026, 12, 14, 19), nz(2026, 12, 15, 5))])
        #expect(result.map(\.day) == [day(2026, 12, 14)])
        #expect(hours(result.first?.seconds) == 8)
    }

    @Test func `Arriving at 2 am and leaving at 5 am is not a night`() {
        #expect(nights([visit("a", nz(2026, 12, 15, 2), nz(2026, 12, 15, 5))]).isEmpty)
    }

    @Test func `Four hours in the window is the line`() {
        #expect(nights([visit("a", nz(2026, 12, 15, 3), nz(2026, 12, 15, 7))]).count == 1)
        #expect(nights([visit("a", nz(2026, 12, 15, 3, 1), nz(2026, 12, 15, 7))]).isEmpty)
        // Time outside the window does not help.
        #expect(nights([visit("a", nz(2026, 12, 14, 12), nz(2026, 12, 15, 0, 30))]).isEmpty)
    }

    @Test func `The night the clocks go forward counts real hours, not clock hours`() {
        // 1 am NZST to 7 am NZDT: six hours on the clock, five real ones.
        let counted = nights([visit("a", iso("2026-09-27T01:00:00+12:00"), iso("2026-09-27T07:00:00+13:00"))])
        #expect(counted.map(\.day) == [day(2026, 9, 26)])
        #expect(hours(counted.first?.seconds) == 5)
        // 11:30 pm to 4 am reads four and a half hours on the clock but is three and a half.
        #expect(nights([visit("b", iso("2026-09-26T23:30:00+12:00"), iso("2026-09-27T04:00:00+13:00"))]).isEmpty)
        // A whole night that weekend is nine hours.
        let whole = nights([visit("c", iso("2026-09-26T18:00:00+12:00"), iso("2026-09-27T09:00:00+13:00"))])
        #expect(hours(whole.first?.seconds) == 9)
    }

    @Test func `The night the clocks go back counts real hours, not clock hours`() {
        // 11 pm NZDT to 2 am NZST: three hours on the clock, four real ones.
        let counted = nights([visit("a", iso("2027-04-03T23:00:00+13:00"), iso("2027-04-04T02:00:00+12:00"))])
        #expect(counted.map(\.day) == [day(2027, 4, 3)])
        #expect(hours(counted.first?.seconds) == 4)
        // 3:01 am NZST to 7 am is just under four hours.
        #expect(nights([visit("b", iso("2027-04-04T03:01:00+12:00"), iso("2027-04-04T07:00:00+12:00"))]).isEmpty)
        let whole = nights([visit("c", iso("2027-04-03T18:00:00+13:00"), iso("2027-04-04T09:00:00+12:00"))])
        #expect(hours(whole.first?.seconds) == 11)
    }

    @Test func `A night split in two by a flaky fix is still one night`() {
        let result = nights([
            visit("a", taupo, nz(2026, 12, 14, 20), nz(2026, 12, 15, 0, 30)),
            visit("b", north(taupo, 80), nz(2026, 12, 15, 0, 50), nz(2026, 12, 15, 4)),
        ])
        #expect(result.count == 1)
        // 9 pm to 4 am with the 20 minute gap counted.
        #expect(hours(result.first?.seconds) == 7)
        #expect(Set(result.first?.visitIDs ?? []) == ["a", "b"])
    }

    @Test func `A long gap at the same place is not filled`() {
        let result = nights([
            visit("a", nz(2026, 12, 14, 20), nz(2026, 12, 14, 23)),
            visit("b", nz(2026, 12, 15, 1), nz(2026, 12, 15, 3, 30)),
        ])
        // 2 h + 2.5 h, the two-hour gap not counted: 4.5 h.
        #expect(hours(result.first?.seconds) == 4.5)
    }

    @Test func `Overlapping visits at one place count their time once`() {
        let result = nights([
            visit("a", nz(2026, 12, 14, 20), nz(2026, 12, 15, 3)),
            visit("b", north(taupo, 30), nz(2026, 12, 14, 22), nz(2026, 12, 15, 8)),
        ])
        #expect(hours(result.first?.seconds) == 10)
    }

    @Test func `Overlapping visits at two places give the night to the longer one`() {
        let elsewhere = north(taupo, 2000)
        let result = nights([
            visit("a", elsewhere, nz(2026, 12, 14, 21), nz(2026, 12, 15, 1)),
            visit("b", taupo, nz(2026, 12, 14, 22), nz(2026, 12, 15, 8)),
        ])
        #expect(result.count == 1)
        #expect(result.first?.coordinate == taupo)
    }

    @Test func `A night split between two places goes to where most of it was`() {
        let result = nights([
            visit("a", napier, nz(2026, 12, 14, 18), nz(2026, 12, 14, 23)),
            visit("b", taupo, nz(2026, 12, 15, 1), nz(2026, 12, 15, 9)),
        ])
        #expect(result.map(\.coordinate) == [taupo])
    }

    @Test func `Tonight counts as in progress once he has stopped for the evening`() {
        let arrival = nz(2026, 12, 15, 17, 30)
        let open = [visit("a", arrival, nil)]
        let evening = TripNights.analyse(open, now: nz(2026, 12, 15, 20))
        #expect(evening.tonight == day(2026, 12, 15))
        #expect(evening.stays.last?.isInProgress == true)
        #expect(evening.stays.last?.nights == 1)
        // In the afternoon he may still move on.
        #expect(TripNights.analyse(open, now: nz(2026, 12, 15, 16)).nights.isEmpty)
        // A late arrival still makes four hours by morning.
        let late = TripNights.analyse([visit("b", nz(2026, 12, 15, 23), nil)], now: nz(2026, 12, 15, 23, 30))
        #expect(late.tonight == day(2026, 12, 15))
        // Arriving at 4 am cannot.
        #expect(TripNights.analyse([visit("c", nz(2026, 12, 16, 4), nil)], now: nz(2026, 12, 16, 5)).nights.isEmpty)
        // After 7 am the night is simply over.
        let morning = TripNights.analyse(open, now: nz(2026, 12, 16, 8))
        #expect(morning.tonight == nil)
        #expect(morning.nights.map(\.day) == [day(2026, 12, 15)])
        #expect(morning.nights.first?.isInProgress == false)
    }

    @Test func `Tonight drops out when he moves on`() {
        let left = TripNights.analyse(
            [visit("a", nz(2026, 12, 15, 17, 30), nz(2026, 12, 15, 21, 30)), visit("b", napier, nz(2026, 12, 15, 23, 30), nil)],
            now: nz(2026, 12, 15, 23, 45)
        )
        #expect(left.stays.count == 1)
        #expect(left.stays.first?.coordinate == napier)
        #expect(left.tonight == day(2026, 12, 15))
    }

    @Test func `A visit still open after several nights is one stay of that many nights`() {
        let analysis = TripNights.analyse([visit("a", nz(2026, 12, 12, 17), nil)], now: nz(2026, 12, 15, 10))
        #expect(analysis.stays.count == 1)
        #expect(analysis.stays.first?.firstDay == day(2026, 12, 12))
        #expect(analysis.stays.first?.nights == 3)
        #expect(analysis.tonight == nil)
    }

    @Test func `Turning recording off ends the open visit there`() {
        let analysis = TripNights.analyse(
            [visit("a", nz(2026, 12, 12, 17), nil)], now: nz(2026, 12, 20, 22), recordingEnded: nz(2026, 12, 13, 12)
        )
        #expect(analysis.nights.map(\.day) == [day(2026, 12, 12)])
        #expect(analysis.tonight == nil)
    }

    @Test func `A missing departure ends at the next visit when that came soon after`() {
        let result = nights([
            visit("a", nz(2026, 12, 14, 18), nil),
            visit("b", napier, nz(2026, 12, 15, 11), nz(2026, 12, 15, 12)),
        ])
        #expect(result.map(\.day) == [day(2026, 12, 14)])
    }

    @Test func `A missing departure with days of silence after it is not guessed`() {
        let analysis = TripNights.analyse([
            visit("a", nz(2026, 12, 10, 18), nil),
            visit("b", napier, nz(2026, 12, 14, 18), nz(2026, 12, 15, 9)),
        ], now: later)
        #expect(analysis.nights.map(\.day) == [day(2026, 12, 14)])
    }

    @Test func `A visit with no arrival covers no time before its departure`() {
        #expect(nights([visit("a", nil, nz(2026, 12, 15, 9))]).isEmpty)
    }

    @Test func `A departure before its arrival is dropped`() {
        #expect(nights([visit("a", nz(2026, 12, 15, 9), nz(2026, 12, 14, 9))]).isEmpty)
    }

    @Test func `Days with no visits are a gap, never filled`() {
        let analysis = TripNights.analyse([
            visit("a", nz(2026, 12, 10, 18), nz(2026, 12, 11, 9)),
            visit("b", nz(2026, 12, 12, 18), nz(2026, 12, 13, 9)),
        ], now: later)
        // Same spot, but the night of the 11th has no data: two stays, not one of three nights.
        #expect(analysis.stays.map(\.nights) == [1, 1])
        let records = analysis.stays.enumerated().map { TripStayRecord(id: "s\($0.offset)", firstDay: $0.element.firstDay, nights: $0.element.nights, coordinate: $0.element.coordinate) }
        let entries = TripLedger.compose(records)
        #expect(entries.map(\.nightNumbers) == [1...1, 2...2])
        #expect(entries.map(\.unrecordedNightsBefore) == [0, 1])
    }

    @Test func `Consecutive nights a few hundred metres apart are one stay`() {
        let analysis = TripNights.analyse([
            visit("a", taupo, nz(2026, 12, 10, 18), nz(2026, 12, 11, 9)),
            visit("b", north(taupo, 150), nz(2026, 12, 11, 17), nz(2026, 12, 12, 9)),
            visit("c", north(taupo, 300), nz(2026, 12, 12, 17), nz(2026, 12, 13, 9)),
            visit("d", north(taupo, 3000), nz(2026, 12, 13, 17), nz(2026, 12, 14, 9)),
        ], now: later)
        #expect(analysis.stays.map(\.nights) == [3, 1])
        #expect(analysis.stays.first?.arrival == nz(2026, 12, 10, 18))
        #expect(analysis.stays.first?.visitIDs == ["a", "b", "c"])
    }

    @Test func `A night on the Cook Strait ferry is not a stay`() {
        let strait = Coordinate(lat: -41.38, lon: 174.55)
        #expect(TripWater.isOnCookStrait(strait))
        let analysis = TripNights.analyse([
            visit("ferry", strait, nz(2026, 12, 15, 1), nz(2026, 12, 15, 6), accuracy: 400),
            visit("picton", picton, nz(2026, 12, 15, 7), nz(2026, 12, 15, 11)),
        ], now: later)
        #expect(analysis.nights.isEmpty)
    }

    @Test(arguments: [
        ("Wellington", -41.2865, 174.7762), ("Picton", -41.2906, 174.0010), ("Owhiro Bay", -41.3450, 174.7600),
        ("Makara Beach", -41.2150, 174.7100), ("Cape Terawhiti", -41.2870, 174.6150), ("Ōkiwi Bay", -41.1100, 173.6600),
        ("Port Underwood", -41.3400, 174.1300), ("Wairau Bar", -41.5000, 174.0700),
    ])
    func `Shore places are not out on the strait`(name: String, lat: Double, lon: Double) {
        #expect(!TripWater.isOnCookStrait(Coordinate(lat: lat, lon: lon)), "\(name)")
    }

    @Test func `Inaccurate and invalid fixes are ignored`() {
        #expect(nights([visit("a", nz(2026, 12, 14, 18), nz(2026, 12, 15, 9), accuracy: 2000)]).isEmpty)
        #expect(nights([visit("a", nz(2026, 12, 14, 18), nz(2026, 12, 15, 9), accuracy: -1)]).isEmpty)
    }

    @Test func `Nights at home are known but not counted`() {
        let home = wellington
        let analysis = TripNights.analyse([
            visit("a", taupo, nz(2026, 12, 10, 18), nz(2026, 12, 11, 9)),
            visit("h", north(home, 50), nz(2026, 12, 11, 18), nz(2026, 12, 13, 9)),
            visit("b", napier, nz(2026, 12, 13, 18), nz(2026, 12, 14, 9)),
        ], now: later, homes: [home])
        #expect(analysis.stays.map(\.coordinate) == [taupo, napier])
        #expect(analysis.homeDays == [day(2026, 12, 11), day(2026, 12, 12)])
        let records = analysis.stays.enumerated().map { TripStayRecord(id: "s\($0.offset)", firstDay: $0.element.firstDay, nights: $0.element.nights, coordinate: $0.element.coordinate) }
        let entries = TripLedger.compose(records, homeDays: analysis.homeDays)
        #expect(entries.map(\.nightNumbers) == [1...1, 2...2])
        #expect(entries.map(\.unrecordedNightsBefore) == [0, 0])
    }

    @Test func `Stops are visits of 20 minutes or more`() {
        let analysis = TripNights.analyse([
            visit("night", taupo, nz(2026, 12, 14, 18), nz(2026, 12, 15, 9)),
            visit("falls", napier, nz(2026, 12, 15, 11), nz(2026, 12, 15, 11, 25)),
            visit("fuel", wellington, nz(2026, 12, 15, 13), nz(2026, 12, 15, 13, 10)),
        ], now: later)
        #expect(analysis.stops.map(\.visitID) == ["night", "falls"])
        #expect(analysis.stops.map(\.isPartOfNight) == [true, false])
    }

    @Test func `Splitting and shuffling visits never changes the nights`() {
        var rng = SplitMix64(seed: 7)
        for _ in 0..<40 {
            let count = Int.random(in: 2...8, using: &rng)
            var visits: [TripVisitSample] = []
            for n in 0..<count {
                let place = north(taupo, Double(n) * 5000)
                var start = nz(2026, 12, 1 + n, 18)
                let end = nz(2026, 12, 2 + n, 8)
                var piece = 0
                while start < end {
                    let length = TimeInterval(Int.random(in: 1800...14_400, using: &rng))
                    let stop = min(end, start.addingTimeInterval(length))
                    visits.append(visit("v\(n)-\(piece)", north(place, Double.random(in: 0...120, using: &rng)), start, stop))
                    start = stop.addingTimeInterval(TimeInterval(Int.random(in: 0...2400, using: &rng)))
                    piece += 1
                }
            }
            visits.shuffle(using: &rng)
            let analysis = TripNights.analyse(visits, now: later)
            #expect(analysis.stays.count == count)
            #expect(analysis.stays.allSatisfy { $0.nights == 1 })
        }
    }
}

@Suite("Trip ledger")
struct TripLedgerTests {
    var counter = 0
    func ids() -> () -> String {
        var n = 0
        return {
            n += 1
            return "new\(n)"
        }
    }

    func stay(_ first: TripDay, _ nights: Int, _ at: Coordinate = taupo, inProgress: Bool = false) -> TripComputedStay {
        TripComputedStay(firstDay: first, nights: nights, coordinate: at, arrival: first.date(hour: 18, calendar: .newZealand), isInProgress: inProgress)
    }

    @Test func `New stays are inserted and running it again changes nothing`() {
        let computed = [stay(day(2026, 12, 1), 2), stay(day(2026, 12, 3), 1, napier)]
        let first = TripLedger.reconcile(computed: computed, stored: [], makeID: ids())
        #expect(first.inserts.map(\.id) == ["new1", "new2"])
        #expect(first.inserts.map(\.nights) == [2, 1])
        let stored = TripLedger.applying(first, to: [])
        #expect(TripLedger.reconcile(computed: computed, stored: stored, makeID: ids()).isEmpty)
    }

    @Test func `A stay that grows keeps its name, note and place`() {
        let stored = [TripStayRecord(
            id: "s", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo, placeID: "doc:1", placeIsUserSet: true,
            name: "The good spot", note: "Level, quiet"
        )]
        let change = TripLedger.reconcile(computed: [stay(day(2026, 12, 1), 3, north(taupo, 200))], stored: stored, makeID: ids())
        #expect(change.inserts.isEmpty && change.deletions.isEmpty)
        let updated = change.updates.first
        #expect(updated?.nights == 3)
        #expect(updated?.name == "The good spot")
        #expect(updated?.note == "Level, quiet")
        #expect(updated?.placeID == "doc:1")
        // He fixed the place, so the coordinate stays his.
        #expect(updated?.coordinate == taupo)
    }

    @Test func `Choosing a camp far from where the phone was never doubles the night`() {
        let computed = [stay(day(2026, 12, 1), 2), stay(day(2026, 12, 3), 1)]
        let stored = [
            TripStayRecord(
                id: "chosen", firstDay: day(2026, 12, 1), nights: 2, coordinate: napier,
                arrival: computed[0].arrival, placeID: "doc:1", placeIsUserSet: true
            ),
            TripStayRecord(id: "next", firstDay: day(2026, 12, 3), nights: 1, coordinate: taupo, arrival: computed[1].arrival),
        ]
        #expect(TripLedger.reconcile(computed: computed, stored: stored, makeID: ids()).isEmpty)
        // The stay it came from grows by a night: the choice still holds and nothing doubles.
        let grown = [stay(day(2026, 11, 30), 3), stay(day(2026, 12, 3), 1)]
        let after = TripLedger.applying(TripLedger.reconcile(computed: grown, stored: stored, makeID: ids()), to: stored)
        #expect(after.count == 2)
        #expect(after.first?.nights == 3)
        #expect(after.first?.coordinate == napier)
    }

    @Test func `A chosen place follows the stay it shares most nights with`() {
        let stored = [TripStayRecord(id: "chosen", firstDay: day(2026, 12, 1), nights: 3, coordinate: napier, placeIsUserSet: true)]
        let far = north(taupo, 20_000)
        let computed = [stay(day(2026, 12, 1), 1, far), stay(day(2026, 12, 2), 2)]
        let change = TripLedger.reconcile(computed: computed, stored: stored, makeID: ids())
        #expect(change.updates.map(\.id) == ["chosen"])
        #expect(change.updates.first?.firstDay == day(2026, 12, 2))
        #expect(change.inserts.map(\.coordinate) == [far])
    }

    @Test func `An automatic coordinate follows the visits`() {
        let stored = [TripStayRecord(id: "s", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo)]
        let moved = north(taupo, 200)
        let change = TripLedger.reconcile(computed: [stay(day(2026, 12, 1), 1, moved)], stored: stored, makeID: ids())
        #expect(change.updates.first?.coordinate == moved)
    }

    @Test func `A deleted stay never comes back, even when it grows`() {
        let stored = [TripStayRecord(id: "s", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo, isDeleted: true)]
        let change = TripLedger.reconcile(computed: [stay(day(2026, 12, 1), 2)], stored: stored, makeID: ids())
        #expect(change.inserts.isEmpty)
        #expect(change.updates.first?.isDeleted == true)
        #expect(change.updates.first?.nights == 2)
        let after = TripLedger.applying(change, to: stored)
        #expect(TripLedger.compose(after).isEmpty)
        // And with no visits behind it any more, the marker is still kept.
        #expect(TripLedger.reconcile(computed: [], stored: after, makeID: ids()).isEmpty)
    }

    @Test func `A stay with nothing behind it goes, unless he edited it`() {
        let plain = TripStayRecord(id: "plain", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo)
        let noted = TripStayRecord(id: "noted", firstDay: day(2026, 12, 5), nights: 1, coordinate: napier, note: "Windy")
        let change = TripLedger.reconcile(computed: [], stored: [plain, noted], makeID: ids())
        #expect(change.deletions == ["plain"])
    }

    @Test func `Two stays that turn out to be one merge, keeping both his edits`() {
        let stored = [
            TripStayRecord(id: "a", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo, name: "Lake front"),
            TripStayRecord(id: "b", firstDay: day(2026, 12, 2), nights: 1, coordinate: north(taupo, 100), note: "Ducks"),
        ]
        let change = TripLedger.reconcile(computed: [stay(day(2026, 12, 1), 2)], stored: stored, makeID: ids())
        let after = TripLedger.applying(change, to: stored)
        #expect(after.count == 1)
        #expect(after.first?.nights == 2)
        #expect(after.first?.name == "Lake front")
        #expect(after.first?.note == "Ducks")
    }

    @Test func `A deleted night merging into an unedited stay keeps it deleted`() {
        let stored = [
            TripStayRecord(id: "a", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo, isDeleted: true),
            TripStayRecord(id: "b", firstDay: day(2026, 12, 2), nights: 1, coordinate: taupo),
        ]
        let after = TripLedger.applying(TripLedger.reconcile(computed: [stay(day(2026, 12, 1), 2)], stored: stored, makeID: ids()), to: stored)
        #expect(after.count == 1)
        #expect(after.first?.isDeleted == true)
    }

    @Test func `Manual stays are never touched by recomputing`() {
        let manual = TripStayRecord(id: "m", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo, name: "Friends", isManual: true)
        let change = TripLedger.reconcile(computed: [stay(day(2026, 12, 1), 1)], stored: [manual], makeID: ids())
        #expect(change.updates.isEmpty && change.deletions.isEmpty)
        #expect(change.inserts.count == 1)
    }

    @Test func `A manual stay wins over the automatic nights it covers`() {
        let records = [
            TripStayRecord(id: "auto", firstDay: day(2026, 12, 1), nights: 4, coordinate: taupo),
            TripStayRecord(id: "m", firstDay: day(2026, 12, 3), nights: 2, coordinate: napier, isManual: true),
        ]
        let entries = TripLedger.compose(records)
        #expect(entries.map(\.id) == ["auto", "m"])
        #expect(entries.map(\.nights) == [2, 2])
        #expect(entries.map(\.nightNumbers) == [1...2, 3...4])
    }

    @Test func `Hidden stays are not counted and do not show as gaps`() {
        let records = [
            TripStayRecord(id: "a", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo),
            TripStayRecord(id: "h", firstDay: day(2026, 12, 2), nights: 2, coordinate: wellington, isHidden: true),
            TripStayRecord(id: "b", firstDay: day(2026, 12, 4), nights: 3, coordinate: napier),
        ]
        let entries = TripLedger.compose(records, tonight: day(2026, 12, 6))
        #expect(entries.map(\.id) == ["a", "b"])
        #expect(entries.map(\.nightNumbers) == [1...1, 2...4])
        #expect(entries.map(\.unrecordedNightsBefore) == [0, 0])
        #expect(entries.map(\.isTonight) == [false, true])
    }

    @Test func `Night labels`() {
        #expect(TripLedger.nightsLabel(41...41) == "Night 41")
        #expect(TripLedger.nightsLabel(41...43) == "Nights 41 to 43")
    }

    @Test func `The trail runs through stays and daytime stops, and its distance is an estimate`() {
        let records = [
            TripStayRecord(id: "a", firstDay: day(2026, 12, 1), nights: 1, coordinate: taupo, arrival: nz(2026, 12, 1, 18)),
            TripStayRecord(id: "b", firstDay: day(2026, 12, 2), nights: 1, coordinate: wellington, arrival: nz(2026, 12, 2, 18)),
        ]
        let entries = TripLedger.compose(records)
        let stops = [
            TripStop(visitID: "n", coordinate: napier, arrival: nz(2026, 12, 2, 11), departure: nz(2026, 12, 2, 12), isPartOfNight: false),
            TripStop(visitID: "x", coordinate: north(napier, 100), arrival: nz(2026, 12, 2, 12, 30), departure: nz(2026, 12, 2, 13), isPartOfNight: false),
            TripStop(visitID: "a", coordinate: taupo, arrival: nz(2026, 12, 1, 18), departure: nz(2026, 12, 2, 9), isPartOfNight: true),
        ]
        let trail = TripLedger.trail(entries, stops: stops)
        #expect(trail == [taupo, napier, wellington])
        let expected = (Geo.distance(taupo, napier) + Geo.distance(napier, wellington)) * 1.3
        #expect(abs(TripLedger.distanceMeters(trail) - expected) < 0.001)
    }

    @Test(arguments: [
        (800.0, nil), (12_400.0, "about 12 km"), (147_000.0, "about 145 km"),
        (1_243_000.0, "about 1,240 km"), (2_430_000.0, "about 2,450 km"),
    ] as [(Double, String?)])
    func `Distances are rounded and worded as about`(meters: Double, expected: String?) {
        #expect(TripLedger.distanceText(meters) == expected)
    }
}

import Foundation
import Observation
import SallyCore

/// What today could be: the ideas behind Today's posters, worked out off the main thread.
///
/// The ideas hold still through the day. They are measured from an anchor, the origin when
/// the day's first ideas were made, which only moves when Sally does, by more than
/// `reanchorDistance`. `DayIdeas` is seeded by the date, so working them out again from the
/// same anchor later in the day gives the same ideas, unless the light that is left rules one
/// out or he has since been there. A new day gives new ideas.
///
/// The anchor and the first few ideas of each day are kept in UserDefaults, so a relaunch at
/// 10 am shows what 8 am showed, and yesterday's lead steps aside tomorrow.
///
/// ```swift
/// planner.update(origin: model.origin, ...)   // cheap: does nothing unless something changed
/// planner.ideas                                // best first
/// ```
@Observable
final class DayPlanner {
    static let shared = DayPlanner()

    /// How far the origin moves before the ideas are made again from the new place.
    static let reanchorDistance: Double = 15_000
    /// How often the clock is allowed to change the ideas: the light is judged per quarter hour.
    static let slot: TimeInterval = 15 * 60
    /// How many of each day's ideas count as shown, for the days after.
    static let rememberedPerDay = 3

    /// Best first. Empty until the first ideas are made, or when there is nothing honest to offer.
    private(set) var ideas: [DayIdea] = []
    /// True once ideas have been made for the current origin.
    private(set) var isReady = false
    /// The origin the ideas were measured from.
    private(set) var anchor: Coordinate?

    private struct Inputs: Equatable {
        var anchor: Coordinate
        var day: String
        var slot: Int
        var profile: TravelProfile
        var savedRevision: Int
        var visited: Set<String>
        var catalogCount: Int
    }

    @ObservationIgnored private var last: Inputs?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Brings the ideas up to date from the app's own state: the one call Today and CarPlay
    /// both make, so the phone and the car always show the same ideas. Call whenever the
    /// origin, the clock, his saved places or the trip change; it returns at once when none of
    /// that matters.
    func update(model: AppModel, store: UserStore, trip: TripLog, origin: Coordinate?, now: Date) {
        guard model.dataState == .ready else { return }
        update(
            catalog: model.catalog, towns: model.gazetteer, origin: origin, now: now, profile: model.profile,
            saved: model.savedSpots(in: store), savedRevision: store.revision, visited: trip.visitedPlaceIDs
        )
    }

    /// Place ids with a bundled photo: a photo makes a stronger poster.
    @ObservationIgnored private lazy var photoIDs = Set(PhotoCatalog.shared.photos.map(\.placeID))

    private func update(
        catalog: PlaceCatalog, towns: TownGazetteer, origin: Coordinate?, now: Date, profile: TravelProfile,
        saved: @autoclosure () -> [SavedSpot], savedRevision: Int, visited: Set<String>
    ) {
        guard let origin, !catalog.isEmpty else { return }
        let calendar = Calendar.newZealand
        let day = Self.dayKey(now, calendar: calendar)
        let anchor = resolveAnchor(origin: origin, day: day)
        let inputs = Inputs(
            anchor: anchor, day: day, slot: Int(now.timeIntervalSince1970 / Self.slot), profile: profile,
            savedRevision: savedRevision, visited: visited, catalogCount: catalog.places.count
        )
        guard inputs != last else { return }
        last = inputs
        let context = DayIdeas.Context(
            catalog: catalog, origin: anchor, now: now, profile: profile, saved: saved(), visited: visited,
            recentlyShown: recentlyShown(before: day, now: now, calendar: calendar), towns: towns, calendar: calendar,
            photoIDs: photoIDs
        )
        let earlier = order(day: day, anchor: anchor)
        task?.cancel()
        task = Task { [weak self] in
            let made = await Self.make(context, keeping: earlier)
            guard !Task.isCancelled, let self else { return }
            self.anchor = anchor
            self.ideas = made
            self.isReady = true
            self.remember(made, day: day, anchor: anchor)
        }
    }

    /// The day's ideas, keeping the order they were first shown in.
    ///
    /// `DayIdeas` picks a spread of kinds, so when the light rules one idea out later in the
    /// day the spread can reshuffle the rest. Asking for a few more than are shown and putting
    /// the ones already shown today back in their places keeps the morning's posters where he
    /// left them; only what can no longer be done drops out. Tonight's camp still leads once
    /// the evening comes.
    @concurrent
    private nonisolated static func make(_ context: DayIdeas.Context, keeping earlier: [String]) async -> [DayIdea] {
        let made = DayIdeas.ideas(from: context, limit: pageCount * 2)
        guard !earlier.isEmpty else { return Array(made.prefix(pageCount)) }
        var result: [DayIdea] = []
        var used: Set<String> = []
        func add(_ idea: DayIdea) {
            if used.insert(idea.hero.id).inserted { result.append(idea) }
        }
        if let first = made.first, first.occasion == .tonight { add(first) }
        let byHero = Dictionary(made.map { ($0.hero.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in earlier { if let idea = byHero[id] { add(idea) } }
        for idea in made { add(idea) }
        return Array(result.prefix(pageCount))
    }

    /// How many ideas Today shows.
    nonisolated static let pageCount = 5

    // MARK: The anchor

    private struct StoredAnchor: Codable {
        var day: String
        var lat: Double
        var lon: Double
    }

    private static let anchorKey = "today.anchor"
    private static let shownKey = "today.shown"
    private static let orderKey = "today.order"

    private struct StoredOrder: Codable {
        var day: String
        var lat: Double
        var lon: Double
        var heroes: [String]
    }

    /// The heroes shown so far today from this anchor, in order.
    private func order(day: String, anchor: Coordinate) -> [String] {
        guard let data = defaults.data(forKey: Self.orderKey),
              let stored = try? JSONDecoder().decode(StoredOrder.self, from: data),
              stored.day == day, stored.lat == anchor.lat, stored.lon == anchor.lon else { return [] }
        return stored.heroes
    }

    /// Today's anchor if Sally is still near it, otherwise `origin`, which becomes the anchor.
    private func resolveAnchor(origin: Coordinate, day: String) -> Coordinate {
        if let data = defaults.data(forKey: Self.anchorKey),
           let stored = try? JSONDecoder().decode(StoredAnchor.self, from: data),
           stored.day == day {
            let kept = Coordinate(lat: stored.lat, lon: stored.lon)
            if Geo.distance(kept, origin) < Self.reanchorDistance { return kept }
        }
        let fresh = StoredAnchor(day: day, lat: origin.lat, lon: origin.lon)
        defaults.set(try? JSONEncoder().encode(fresh), forKey: Self.anchorKey)
        return origin
    }

    // MARK: What was shown

    /// Hero id to the day it was first shown ("2026-12-15").
    private var shown: [String: String] {
        get { (defaults.dictionary(forKey: Self.shownKey) as? [String: String]) ?? [:] }
        set { defaults.set(newValue, forKey: Self.shownKey) }
    }

    /// Heroes shown on earlier days, as days ago. Today's own ideas never count, so they
    /// cannot push themselves out during the day.
    private func recentlyShown(before day: String, now: Date, calendar: Calendar) -> [String: Int] {
        var result: [String: Int] = [:]
        let today = calendar.startOfDay(for: now)
        for (hero, shownDay) in shown where shownDay != day {
            guard let date = Self.date(fromKey: shownDay, calendar: calendar),
                  let ago = calendar.dateComponents([.day], from: date, to: today).day, ago > 0 else { continue }
            result[hero] = ago
        }
        return result
    }

    private func remember(_ ideas: [DayIdea], day: String, anchor: Coordinate) {
        let order = StoredOrder(day: day, lat: anchor.lat, lon: anchor.lon, heroes: ideas.map(\.hero.id))
        defaults.set(try? JSONEncoder().encode(order), forKey: Self.orderKey)
        var shown = shown
        for idea in ideas.prefix(Self.rememberedPerDay) where shown[idea.hero.id] != day {
            shown[idea.hero.id] = day
        }
        // Two weeks is all the ranking looks at.
        let calendar = Calendar.newZealand
        if let today = Self.date(fromKey: day, calendar: calendar) {
            shown = shown.filter { _, value in
                guard let date = Self.date(fromKey: value, calendar: calendar) else { return false }
                return (calendar.dateComponents([.day], from: date, to: today).day ?? 99) <= 14
            }
        }
        self.shown = shown
    }

    // MARK: Days

    nonisolated static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private nonisolated static func date(fromKey key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

extension AppModel {
    /// His saved things as the day's ideas need them: dataset places he saved and his own
    /// placed pins.
    func savedSpots(in store: UserStore) -> [SavedSpot] {
        savedItems(in: store).compactMap { item in
            guard let coordinate = item.coordinate else { return nil }
            return SavedSpot(
                id: item.id, name: item.name, coordinate: coordinate, listName: item.primaryListName,
                isApproximate: item.isApproximate, placeID: item.place?.id
            )
        }
    }
}

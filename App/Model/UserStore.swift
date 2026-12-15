import Foundation
import Observation
import SallyCore
import SwiftData

// What Malin creates: saved places, diesel prices he logs, fill-ups. Everything else is the
// bundled dataset. Records key on `Place.id`, which is stable across dataset rebuilds.

/// A place Malin saved, with an optional note ("good quiet spot, level parking").
@Model
final class SavedPlace {
    @Attribute(.unique) var placeID: String
    var savedAt: Date
    var note: String?

    init(placeID: String, savedAt: Date = AppClock.now, note: String? = nil) {
        self.placeID = placeID
        self.savedAt = savedAt
        self.note = note
    }
}

/// A diesel price Malin saw at a station. Always shown with its age; never presented as live.
@Model
final class DieselPriceLog {
    var placeID: String
    /// Price in cents per litre, for example 189.9.
    var centsPerLitre: Double
    var loggedAt: Date

    init(placeID: String, centsPerLitre: Double, loggedAt: Date = AppClock.now) {
        self.placeID = placeID
        self.centsPerLitre = centsPerLitre
        self.loggedAt = loggedAt
    }
}

/// Where an own pin came from.
nonisolated enum PinSource: String, Codable, Sendable, CaseIterable {
    /// A Google Takeout "Saved" list CSV.
    case googleSavedList
    /// Google Takeout "Saved Places.json" (starred places).
    case googleStarred
    /// Google Takeout "Labeled places.json" (home, work).
    case googleLabeled
    /// Shared into Sally from the Google Maps share sheet.
    case googleShare
    /// Dropped by hand in Sally.
    case manual
}

/// Whether an own pin has coordinates yet.
nonisolated enum PinGeocodeState: String, Codable, Sendable, CaseIterable {
    /// Has coordinates, from the export or the geocoder.
    case resolved
    /// No coordinates yet; the background geocoder should try when there is signal.
    case needsGeocoding
    /// The geocoder could not place it. Listed for Malin to fix or skip.
    case failed
}

/// How well a pin's coordinates are known.
nonisolated enum CoordinateAccuracy: String, Codable, Sendable, CaseIterable {
    /// From the export or a precise geocoder hit. Distances are shown as they are.
    case exact
    /// Decoded from a coarse id or geocoded from a vague name. Distances read "about 3 km".
    case approximate
}

/// One of Malin's own pins: a place that is not in the bundled dataset, imported from Google
/// Maps or shared in. Keyed on `key`, which the importer derives from the Google feature id,
/// then the URL, then name plus rounded position, so re-imports update rather than duplicate.
///
/// Nonisolated so `PinWriter` can import and remove thousands of pins on its own context,
/// off the main actor. Each instance still belongs to the one context that fetched it.
@Model
nonisolated final class SavedPin {
    @Attribute(.unique) var key: String
    var name: String
    /// Nil until resolved. Stored as two optionals so SwiftData can index and sort them.
    var latitude: Double?
    var longitude: Double?
    var address: String?
    var note: String?
    /// Every Google list this pin appeared in ("Want to go", "Favourite places").
    var listNames: [String]
    var googleURL: String?
    private var sourceRaw: String
    private var geocodeStateRaw: String
    private var accuracyRaw: String = CoordinateAccuracy.exact.rawValue
    var createdAt: Date
    var updatedAt: Date
    /// Google Maps tags ("hot pools; free"), as exported.
    var tags: [String] = []
    /// Google's per-place comment field, when it says something.
    var comment: String?
    /// Every other key this place is known by (Google cid, place id, link), so a re-import
    /// matches it whichever key Google gives this time. Never includes `key`.
    var aliasKeys: [String] = []
    /// ISO 3166-1 alpha-2, when the export said.
    var countryCode: String?
    /// What to search for when pinpointing it: the name, plus the address when it helps.
    /// Malin can edit it from Places to check.
    var refineQuery: String?
    private var refineStateRaw: String = PinRefineState.notNeeded.rawValue
    /// Lookups tried that failed for a passing reason (no signal, server error).
    var refineAttempts: Int = 0

    init(
        key: String, name: String, coordinate: Coordinate? = nil, address: String? = nil, note: String? = nil,
        listNames: [String] = [], googleURL: String? = nil, source: PinSource,
        accuracy: CoordinateAccuracy = .exact, createdAt: Date = AppClock.now
    ) {
        self.key = key
        self.name = name
        self.latitude = coordinate?.lat
        self.longitude = coordinate?.lon
        self.address = address
        self.note = note
        self.listNames = listNames
        self.googleURL = googleURL
        self.sourceRaw = source.rawValue
        self.geocodeStateRaw = (coordinate == nil ? PinGeocodeState.needsGeocoding : .resolved).rawValue
        self.accuracyRaw = accuracy.rawValue
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var coordinate: Coordinate? {
        get {
            guard let latitude, let longitude else { return nil }
            return Coordinate(lat: latitude, lon: longitude)
        }
        set {
            latitude = newValue?.lat
            longitude = newValue?.lon
        }
    }

    var source: PinSource {
        get { PinSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var geocodeState: PinGeocodeState {
        get { PinGeocodeState(rawValue: geocodeStateRaw) ?? .needsGeocoding }
        set { geocodeStateRaw = newValue.rawValue }
    }

    var accuracy: CoordinateAccuracy {
        get { CoordinateAccuracy(rawValue: accuracyRaw) ?? .exact }
        set { accuracyRaw = newValue.rawValue }
    }

    /// Where the background refiner is with this pin. See `PinRefiner`.
    var refineState: PinRefineState {
        get { PinRefineState(rawValue: refineStateRaw) ?? .notNeeded }
        set { refineStateRaw = newValue.rawValue }
    }

    /// True for pins that came from a Google Takeout import (not shares or hand-dropped pins).
    var isImported: Bool { source.isTakeoutImport }

    /// Every key this pin answers to: `key` first, then `aliasKeys`.
    var allKeys: [String] { [key] + aliasKeys }
}

/// The background refiner's progress with one pin.
nonisolated enum PinRefineState: String, Codable, Sendable, CaseIterable {
    /// Exact already, or nothing to search for.
    case notNeeded
    /// Waiting for a lookup: approximate, unplaced or unnamed.
    case pending
    /// A lookup found it: now exact (or named).
    case refined
    /// A lookup ran and found nothing convincing. Listed in Places to check.
    case unmatched
    /// Malin chose to leave it as it is.
    case skipped
}

extension PinSource {
    /// Saved lists, starred places and labelled places from Google Takeout.
    nonisolated var isTakeoutImport: Bool {
        switch self {
        case .googleSavedList, .googleStarred, .googleLabeled: true
        case .googleShare, .manual: false
        }
    }
}

/// What an importer hands `UserStore.upsertPins(_:)`: one row of an export, before it is
/// merged with what is already stored.
nonisolated struct PinRecord: Hashable, Sendable {
    var key: String
    var name: String
    var coordinate: Coordinate?
    var address: String?
    var note: String?
    var listNames: [String]
    var googleURL: String?
    var source: PinSource
    var accuracy: CoordinateAccuracy
    var tags: [String] = []
    var comment: String?
    /// Other keys the place is known by (see `SavedPin.aliasKeys`). Matching uses all of them.
    var aliasKeys: [String] = []
    var countryCode: String?
    /// What the refiner should search for. Nil when there is nothing to search by.
    var geocodeQuery: String?

    init(
        key: String, name: String, coordinate: Coordinate? = nil, address: String? = nil, note: String? = nil,
        listNames: [String] = [], googleURL: String? = nil, source: PinSource, accuracy: CoordinateAccuracy = .exact
    ) {
        self.key = key
        self.name = name
        self.coordinate = coordinate
        self.address = address
        self.note = note
        self.listNames = listNames
        self.googleURL = googleURL
        self.source = source
        self.accuracy = accuracy
    }

    /// `key` and `aliasKeys`.
    var allKeys: [String] { [key] + aliasKeys }

    /// What the refiner should do with a pin that has this record's position and name.
    var initialRefineState: PinRefineState {
        let unplacedOrRough = coordinate == nil || accuracy == .approximate
        if unplacedOrRough, geocodeQuery != nil { return .pending }
        if name.isEmpty, coordinate != nil { return .pending }
        return .notNeeded
    }
}

/// A tank fill.
@Model
final class FillUp {
    var date: Date
    var litres: Double
    /// Total paid in NZ dollars.
    var totalCost: Double
    var odometerKm: Int?
    var placeID: String?

    init(date: Date = AppClock.now, litres: Double, totalCost: Double, odometerKm: Int? = nil, placeID: String? = nil) {
        self.date = date
        self.litres = litres
        self.totalCost = totalCost
        self.odometerKm = odometerKm
        self.placeID = placeID
    }

    /// Cents per litre paid.
    var centsPerLitre: Double { litres > 0 ? totalCost / litres * 100 : 0 }
}

/// A logged diesel price as a value, for lists and undo.
nonisolated struct DieselPriceSnapshot: Hashable, Sendable {
    var placeID: String
    var centsPerLitre: Double
    var loggedAt: Date

    @MainActor
    init(_ log: DieselPriceLog) {
        placeID = log.placeID
        centsPerLitre = log.centsPerLitre
        loggedAt = log.loggedAt
    }
}

/// A fill-up's values, for the edit form and undo.
nonisolated struct FillUpSnapshot: Hashable, Sendable {
    var date: Date
    var litres: Double
    var totalCost: Double
    var odometerKm: Int?
    var placeID: String?

    init(date: Date, litres: Double, totalCost: Double, odometerKm: Int?, placeID: String?) {
        self.date = date
        self.litres = litres
        self.totalCost = totalCost
        self.odometerKm = odometerKm
        self.placeID = placeID
    }

    @MainActor
    init(_ fillUp: FillUp) {
        self.init(
            date: fillUp.date, litres: fillUp.litres, totalCost: fillUp.totalCost,
            odometerKm: fillUp.odometerKm, placeID: fillUp.placeID
        )
    }
}

/// SwiftData store for Malin's own records. Views may also use `@Query` directly: the root
/// view installs `container` with `.modelContainer(_:)`.
///
/// Every mutating call saves immediately. Reads return newest first.
@Observable
final class UserStore {
    static let shared = UserStore()

    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    /// Bumped on every write, so views reading through this API refresh.
    private(set) var revision = 0

    /// Every model in the store. Adding a model is a lightweight migration that SwiftData
    /// does on open (`TripStoreMigrationTests` opens a store made before the trip log).
    static let models: [any PersistentModel.Type] = [
        SavedPlace.self, SavedPin.self, DieselPriceLog.self, FillUp.self, TripVisit.self, TripStay.self,
    ]

    /// `url` is for tests; the app uses the default store.
    init(inMemory: Bool = false, url: URL? = nil) {
        let schema = Schema(Self.models)
        let configuration = if let url {
            ModelConfiguration(schema: schema, url: url)
        } else {
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // A store that cannot open must not take the dashboard down with it.
            container = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
    }

    // MARK: Saved places

    func isSaved(_ placeID: String) -> Bool {
        _ = revision
        return savedPlace(placeID) != nil
    }

    func savedPlace(_ placeID: String) -> SavedPlace? {
        _ = revision
        var descriptor = FetchDescriptor<SavedPlace>(predicate: #Predicate { $0.placeID == placeID })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// All saved places, newest first.
    func savedPlaces() -> [SavedPlace] {
        _ = revision
        let descriptor = FetchDescriptor<SavedPlace>(sortBy: [SortDescriptor(\.savedAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Saves a place, or updates its note if already saved.
    func save(_ placeID: String, note: String? = nil) {
        if let existing = savedPlace(placeID) {
            if let note { existing.note = note }
        } else {
            context.insert(SavedPlace(placeID: placeID, note: note))
        }
        commit()
    }

    func unsave(_ placeID: String) {
        if let existing = savedPlace(placeID) { context.delete(existing) }
        commit()
    }

    /// Saves if not saved, unsaves if saved. Returns the new state.
    @discardableResult
    func toggleSaved(_ placeID: String) -> Bool {
        if isSaved(placeID) {
            unsave(placeID)
            return false
        }
        save(placeID)
        return true
    }

    func setNote(_ note: String?, for placeID: String) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if let existing = savedPlace(placeID) {
            existing.note = value
        } else {
            context.insert(SavedPlace(placeID: placeID, note: value))
        }
        commit()
    }

    // MARK: Diesel prices

    func logDieselPrice(_ centsPerLitre: Double, at placeID: String, loggedAt: Date = AppClock.now) {
        context.insert(DieselPriceLog(placeID: placeID, centsPerLitre: centsPerLitre, loggedAt: loggedAt))
        commit()
    }

    /// The most recent price logged at a station, if any.
    func latestDieselPrice(at placeID: String) -> DieselPriceLog? {
        dieselPrices(at: placeID, limit: 1).first
    }

    /// Prices logged at a station, newest first.
    func dieselPrices(at placeID: String, limit: Int? = nil) -> [DieselPriceLog] {
        _ = revision
        var descriptor = FetchDescriptor<DieselPriceLog>(
            predicate: #Predicate { $0.placeID == placeID },
            sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]
        )
        if let limit { descriptor.fetchLimit = limit }
        return (try? context.fetch(descriptor)) ?? []
    }

    /// The latest logged price at each of `placeIDs`, keyed by place id. One fetch for a
    /// whole list, so a ranked list of stations does not query per row.
    func latestDieselPrices(at placeIDs: Set<String>) -> [String: DieselPriceSnapshot] {
        _ = revision
        guard !placeIDs.isEmpty else { return [:] }
        let ids = Array(placeIDs)
        let descriptor = FetchDescriptor<DieselPriceLog>(
            predicate: #Predicate { ids.contains($0.placeID) },
            sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]
        )
        var latest: [String: DieselPriceSnapshot] = [:]
        for log in (try? context.fetch(descriptor)) ?? [] where latest[log.placeID] == nil {
            latest[log.placeID] = DieselPriceSnapshot(log)
        }
        return latest
    }

    /// The most recent price logged anywhere, to prefill the next entry.
    func latestDieselPriceAnywhere() -> DieselPriceLog? {
        _ = revision
        var descriptor = FetchDescriptor<DieselPriceLog>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Deletes a logged price and returns what it held, for undo.
    @discardableResult
    func deleteDieselPrice(_ log: DieselPriceLog) -> DieselPriceSnapshot {
        let snapshot = DieselPriceSnapshot(log)
        context.delete(log)
        commit()
        return snapshot
    }

    /// Puts back a price removed with `deleteDieselPrice(_:)`.
    func restoreDieselPrice(_ snapshot: DieselPriceSnapshot) {
        logDieselPrice(snapshot.centsPerLitre, at: snapshot.placeID, loggedAt: snapshot.loggedAt)
    }

    // MARK: Fill-ups

    func addFillUp(litres: Double, totalCost: Double, odometerKm: Int? = nil, placeID: String? = nil, date: Date = AppClock.now) {
        context.insert(FillUp(date: date, litres: litres, totalCost: totalCost, odometerKm: odometerKm, placeID: placeID))
        commit()
    }

    /// Saves edits to a fill-up.
    func updateFillUp(_ fillUp: FillUp, with values: FillUpSnapshot) {
        fillUp.date = values.date
        fillUp.litres = values.litres
        fillUp.totalCost = values.totalCost
        fillUp.odometerKm = values.odometerKm
        fillUp.placeID = values.placeID
        commit()
    }

    /// Deletes a fill-up and returns what it held, for undo.
    @discardableResult
    func deleteFillUp(_ fillUp: FillUp) -> FillUpSnapshot {
        let snapshot = FillUpSnapshot(fillUp)
        context.delete(fillUp)
        commit()
        return snapshot
    }

    /// Puts back a fill-up removed with `deleteFillUp(_:)`.
    func restoreFillUp(_ snapshot: FillUpSnapshot) {
        addFillUp(
            litres: snapshot.litres, totalCost: snapshot.totalCost, odometerKm: snapshot.odometerKm,
            placeID: snapshot.placeID, date: snapshot.date
        )
    }

    /// All fill-ups, newest first.
    func fillUps() -> [FillUp] {
        _ = revision
        let descriptor = FetchDescriptor<FillUp>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    // MARK: Own pins

    /// One pin by its stable key.
    func pin(key: String) -> SavedPin? {
        allPins().first { $0.key == key }
    }

    /// All own pins, newest first. Cached per revision, so thousands of pins stay cheap to
    /// read on every dashboard refresh.
    func pins() -> [SavedPin] {
        allPins()
    }

    /// Inserts new pins and updates existing ones, in one save. Re-importing never
    /// duplicates: a record matches a stored pin when any of their keys (`key` plus
    /// `aliasKeys`) agree. See `PinMerge.apply(_:to:in:)` for the merge rules.
    ///
    /// Runs on the main context. For a whole import use `importPins(_:progress:)`, which
    /// does the same work off the main actor.
    @discardableResult
    func upsertPins(_ records: [PinRecord]) -> (inserted: Int, updated: Int) {
        var index = PinMerge.Index(allPins())
        let result = PinMerge.apply(records, to: &index, in: context, now: AppClock.now, progress: nil)
        commit()
        return result
    }

    /// Sets or clears the note on one of Malin's own pins.
    func setNote(_ note: String?, forPin key: String) {
        guard let pin = pin(key: key) else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        pin.note = (trimmed?.isEmpty ?? true) ? nil : trimmed
        pin.updatedAt = AppClock.now
        commit()
    }

    /// Changes one pin and saves. For the refiner and Places to check.
    func editPin(key: String, _ edit: (SavedPin) -> Void) {
        guard let pin = pin(key: key) else { return }
        edit(pin)
        pin.updatedAt = AppClock.now
        commit()
    }

    /// Deletes a pin and returns what it held, for undo.
    @discardableResult
    func removePin(key: String) -> PinSnapshot? {
        guard let pin = pin(key: key) else { return nil }
        let snapshot = PinSnapshot(pin)
        context.delete(pin)
        commit()
        return snapshot
    }

    /// Puts back a pin removed with `removePin(key:)`.
    func restorePin(_ snapshot: PinSnapshot) {
        guard pin(key: snapshot.key) == nil else { return }
        context.insert(snapshot.makePin())
        commit()
    }

    @ObservationIgnored private var pinCache: (revision: Int, pins: [SavedPin])?
    @ObservationIgnored var pinItemCache: (revision: Int, items: [SavedItem])?

    private func allPins() -> [SavedPin] {
        if let pinCache, pinCache.revision == revision { return pinCache.pins }
        let descriptor = FetchDescriptor<SavedPin>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let pins = (try? context.fetch(descriptor)) ?? []
        pinCache = (revision, pins)
        return pins
    }

    // MARK: Deleting

    /// Deletes any record from this store.
    func delete(_ record: some PersistentModel) {
        context.delete(record)
        commit()
    }

    private func commit() {
        try? context.save()
        revision += 1
    }

    /// Call after another context (see `PinWriter`) saved changes to the store, so views and
    /// caches read them.
    func storeChangedElsewhere() {
        pinCache = nil
        pinItemCache = nil
        revision += 1
    }
}

/// The merge rules for own pins, shared by the main context and `PinWriter`.
///
/// For a stored pin that a record matches:
/// - name, address, note, comment and Google URL take the new value when it is not empty;
/// - list names, tags and alias keys are the union, in first-seen order;
/// - coordinates are never cleared; approximate ones never overwrite exact ones; a pin that
///   gains coordinates becomes `resolved`;
/// - a pin the refiner already pinpointed or Malin skipped keeps that state.
nonisolated enum PinMerge {
    /// Stored pins by every key they answer to.
    struct Index {
        private(set) var byKey: [String: SavedPin] = [:]

        init(_ pins: [SavedPin]) {
            for pin in pins { insert(pin) }
        }

        mutating func insert(_ pin: SavedPin) {
            for key in pin.allKeys where byKey[key] == nil { byKey[key] = pin }
        }

        func match(_ record: PinRecord) -> SavedPin? {
            for key in record.allKeys { if let pin = byKey[key] { return pin } }
            return nil
        }
    }

    /// Applies `records` to `context` without saving. `progress` gets the fraction done,
    /// every 50 records.
    static func apply(
        _ records: [PinRecord], to index: inout Index, in context: ModelContext, now: Date,
        progress: (@Sendable (Double) -> Void)?
    ) -> (inserted: Int, updated: Int) {
        var inserted = 0, updated = 0
        for (offset, record) in records.enumerated() {
            if offset % 50 == 0 { progress?(Double(offset) / Double(max(1, records.count))) }
            if let pin = index.match(record) {
                update(pin, with: record, now: now)
                index.insert(pin)
                updated += 1
            } else {
                let pin = SavedPin(
                    key: record.key, name: record.name, coordinate: record.coordinate, address: record.address,
                    note: record.note, listNames: record.listNames, googleURL: record.googleURL,
                    source: record.source, accuracy: record.accuracy, createdAt: now
                )
                pin.tags = record.tags
                pin.comment = record.comment
                pin.aliasKeys = record.aliasKeys.filter { $0 != record.key }
                pin.countryCode = record.countryCode
                pin.refineQuery = record.geocodeQuery
                pin.refineState = record.initialRefineState
                context.insert(pin)
                index.insert(pin)
                inserted += 1
            }
        }
        progress?(1)
        return (inserted, updated)
    }

    private static func update(_ pin: SavedPin, with record: PinRecord, now: Date) {
        if !record.name.isEmpty { pin.name = record.name }
        if let address = record.address, !address.isEmpty { pin.address = address }
        if let note = record.note, !note.isEmpty { pin.note = note }
        if let comment = record.comment, !comment.isEmpty { pin.comment = comment }
        if let url = record.googleURL, !url.isEmpty { pin.googleURL = url }
        if let code = record.countryCode, !code.isEmpty { pin.countryCode = code }
        if pin.refineQuery == nil { pin.refineQuery = record.geocodeQuery }
        for list in record.listNames where !pin.listNames.contains(list) { pin.listNames.append(list) }
        for tag in record.tags where !pin.tags.contains(tag) { pin.tags.append(tag) }
        for key in record.allKeys where key != pin.key && !pin.aliasKeys.contains(key) { pin.aliasKeys.append(key) }
        // Real coordinates replace missing or approximate ones, never exact ones with
        // approximate ones.
        if let coordinate = record.coordinate,
           pin.coordinate == nil || pin.accuracy == .approximate || record.accuracy == .exact {
            if !(pin.accuracy == .exact && pin.coordinate != nil && record.accuracy == .approximate) {
                pin.coordinate = coordinate
                pin.accuracy = record.accuracy
                pin.geocodeState = .resolved
            }
        }
        switch pin.refineState {
        case .refined, .skipped: break
        case .notNeeded, .pending, .unmatched:
            let fresh = PinRefineState.forPin(
                hasCoordinate: pin.coordinate != nil, approximate: pin.accuracy == .approximate,
                hasName: !pin.name.isEmpty, hasQuery: pin.refineQuery != nil
            )
            // A place Sally already looked for and could not find stays listed, unless
            // the new export settled it.
            if !(pin.refineState == .unmatched && fresh == .pending) { pin.refineState = fresh }
        }
        pin.updatedAt = now
    }
}

extension PinRefineState {
    nonisolated static func forPin(hasCoordinate: Bool, approximate: Bool, hasName: Bool, hasQuery: Bool) -> PinRefineState {
        if (!hasCoordinate || approximate), hasQuery { return .pending }
        if !hasName, hasCoordinate { return .pending }
        return .notNeeded
    }
}

/// Everything a stored pin holds, as a value: for undoing a removal and for moving pins
/// between contexts.
nonisolated struct PinSnapshot: Hashable, Sendable {
    var key: String
    var name: String
    var coordinate: Coordinate?
    var address: String?
    var note: String?
    var listNames: [String]
    var googleURL: String?
    var source: PinSource
    var geocodeState: PinGeocodeState
    var accuracy: CoordinateAccuracy
    var createdAt: Date
    var updatedAt: Date
    var tags: [String]
    var comment: String?
    var aliasKeys: [String]
    var countryCode: String?
    var refineQuery: String?
    var refineState: PinRefineState
    var refineAttempts: Int

    init(_ pin: SavedPin) {
        key = pin.key
        name = pin.name
        coordinate = pin.coordinate
        address = pin.address
        note = pin.note
        listNames = pin.listNames
        googleURL = pin.googleURL
        source = pin.source
        geocodeState = pin.geocodeState
        accuracy = pin.accuracy
        createdAt = pin.createdAt
        updatedAt = pin.updatedAt
        tags = pin.tags
        comment = pin.comment
        aliasKeys = pin.aliasKeys
        countryCode = pin.countryCode
        refineQuery = pin.refineQuery
        refineState = pin.refineState
        refineAttempts = pin.refineAttempts
    }

    /// A new model object holding exactly these values.
    func makePin() -> SavedPin {
        let pin = SavedPin(
            key: key, name: name, coordinate: coordinate, address: address, note: note, listNames: listNames,
            googleURL: googleURL, source: source, accuracy: accuracy, createdAt: createdAt
        )
        pin.geocodeState = geocodeState
        pin.updatedAt = updatedAt
        pin.tags = tags
        pin.comment = comment
        pin.aliasKeys = aliasKeys
        pin.countryCode = countryCode
        pin.refineQuery = refineQuery
        pin.refineState = refineState
        pin.refineAttempts = refineAttempts
        return pin
    }
}

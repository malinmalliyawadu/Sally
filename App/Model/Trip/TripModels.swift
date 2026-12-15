import Foundation
import SallyCore
import SwiftData

// The trip log's stored records. They live in `UserStore`'s container next to saved places
// and pins, and never leave the phone.

/// One visit as the system reported it: where the van stopped and from when to when. The
/// raw material; stays are worked out from these by `TripNights`.
@Model
final class TripVisit {
    @Attribute(.unique) var visitID: String
    var latitude: Double
    var longitude: Double
    /// Metres. Negative when the system said the position is not valid.
    var horizontalAccuracy: Double
    /// Nil when the system could not say when he got there.
    var arrival: Date?
    /// Nil while he is still there, or when the system never said he left.
    var departure: Date?
    /// When the phone heard about it (the last time, for a visit reported twice).
    var receivedAt: Date
    /// Written by `-sallySeedTrip`. Never set on a real visit.
    var isSeed: Bool = false

    init(
        visitID: String = UUID().uuidString, coordinate: Coordinate, horizontalAccuracy: Double,
        arrival: Date?, departure: Date?, receivedAt: Date, isSeed: Bool = false
    ) {
        self.visitID = visitID
        latitude = coordinate.lat
        longitude = coordinate.lon
        self.horizontalAccuracy = horizontalAccuracy
        self.arrival = arrival
        self.departure = departure
        self.receivedAt = receivedAt
        self.isSeed = isSeed
    }

    var coordinate: Coordinate {
        get { Coordinate(lat: latitude, lon: longitude) }
        set {
            latitude = newValue.lat
            longitude = newValue.lon
        }
    }

    var sample: TripVisitSample {
        TripVisitSample(id: visitID, coordinate: coordinate, accuracy: horizontalAccuracy, arrival: arrival, departure: departure)
    }
}

/// A stay: the nights worked out from visits, plus what Malin decided about it (its name, a
/// note, the right place, hidden or deleted). Stays he adds by hand are `isManual`.
///
/// Recomputing updates the days and coordinate of automatic stays (see
/// `TripLedger.reconcile`) and never touches the name, note, place or flags. A deleted stay
/// keeps its record with `deletedAt` set, so it never comes back.
@Model
final class TripStay {
    @Attribute(.unique) var stayID: String
    /// The first night, as `TripDay.index` (days since 1970-01-01, New Zealand calendar).
    var firstDay: Int
    var nights: Int
    var latitude: Double
    var longitude: Double
    var arrival: Date?
    var placeID: String?
    var placeIsUserSet: Bool = false
    /// Malin's name for it. Nil means the automatic one.
    var name: String?
    /// The automatic name ("Lake Taupō Holiday Park", "Near Twizel"), kept so the log reads
    /// right before the dataset has loaded. Worked out again in the foreground.
    var autoName: String?
    var note: String?
    var isHidden: Bool = false
    var isManual: Bool = false
    var deletedAt: Date?
    /// Written by `-sallySeedTrip`. Never set on a real stay.
    var isSeed: Bool = false
    var createdAt: Date
    var updatedAt: Date

    init(_ record: TripStayRecord, isSeed: Bool = false, now: Date) {
        stayID = record.id
        firstDay = record.firstDay.index
        nights = record.nights
        latitude = record.coordinate.lat
        longitude = record.coordinate.lon
        createdAt = now
        updatedAt = now
        self.isSeed = isSeed
        apply(record, now: now)
    }

    var record: TripStayRecord {
        TripStayRecord(
            id: stayID, firstDay: TripDay(index: firstDay), nights: nights,
            coordinate: Coordinate(lat: latitude, lon: longitude), arrival: arrival, placeID: placeID,
            placeIsUserSet: placeIsUserSet, name: name, note: note, isHidden: isHidden, isManual: isManual,
            isDeleted: deletedAt != nil
        )
    }

    /// Takes every value of `record`.
    func apply(_ record: TripStayRecord, now: Date) {
        firstDay = record.firstDay.index
        nights = record.nights
        latitude = record.coordinate.lat
        longitude = record.coordinate.lon
        arrival = record.arrival
        placeID = record.placeID
        placeIsUserSet = record.placeIsUserSet
        name = record.name
        note = record.note
        isHidden = record.isHidden
        isManual = record.isManual
        if record.isDeleted, deletedAt == nil { deletedAt = now }
        if !record.isDeleted { deletedAt = nil }
        updatedAt = now
    }
}

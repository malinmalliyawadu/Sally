import Foundation
import SallyCore

/// The information screen behind Maps: what Malin sees when he comes back to Sally after
/// starting directions. Key facts as label and value pairs, and a Directions button.
nonisolated struct CarPlayDetails: Hashable, Sendable {
    struct Row: Hashable, Sendable {
        var title: String
        var detail: String
    }

    var title: String
    var rows: [Row]
    /// False for a pin with nowhere to go (`Directions.isAvailable(for:)`).
    var canGo: Bool

    /// `CPInformationTemplate` shows at most this many rows.
    static let maximumRows = 10
    static let directionsTitle = "Directions"
}

nonisolated extension CarPlayContent {
    /// Details for a destination, measured from `origin` when there is one.
    ///
    /// - Parameter loggedDiesel: the last diesel price Malin logged at this station, which
    ///   is always shown with its age and never as a live price.
    static func details(
        _ destination: CarPlayDestination, origin: Coordinate?, now: Date,
        savedNote: String? = nil, loggedDiesel: (centsPerLitre: Double, loggedAt: Date)? = nil
    ) -> CarPlayDetails {
        typealias Row = CarPlayDetails.Row
        var rows: [Row] = []
        if let origin, let coordinate = destination.coordinate {
            rows.append(Row(title: "Distance", detail: Phrase.capitalisedLead(distance(Geo.distance(origin, coordinate), approximate: destination.isApproximate))))
        }

        switch destination {
        case .place(let place, _):
            rows += placeRows(place, now: now, loggedDiesel: loggedDiesel)
            if let savedNote, !savedNote.isEmpty { rows.append(Row(title: "Your note", detail: savedNote)) }
        case .saved(let item, _):
            if let place = item.place {
                rows += placeRows(place, now: now, loggedDiesel: loggedDiesel)
            } else if !item.listNames.isEmpty {
                rows.append(Row(title: item.listNames.count == 1 ? "List" : "Lists", detail: item.listNames.joined(separator: ", ")))
            } else if let subtitle = item.subtitle, !subtitle.isEmpty {
                rows.append(Row(title: "Address", detail: subtitle))
            }
            if let note = item.note, !note.isEmpty { rows.append(Row(title: "Your note", detail: note)) }
        }
        return CarPlayDetails(
            title: destination.name,
            rows: Array(rows.prefix(CarPlayDetails.maximumRows)),
            canGo: destination.canGo
        )
    }

    /// The facts that decide whether a place is usable right now, in SallyCore's words.
    private static func placeRows(
        _ place: Place, now: Date, loggedDiesel: (centsPerLitre: Double, loggedAt: Date)?
    ) -> [CarPlayDetails.Row] {
        typealias Row = CarPlayDetails.Row
        var rows: [Row] = []
        if let camp = place.camp {
            rows.append(Row(title: "Type", detail: camp.displayName))
            let cost = camp.costText.flatMap { $0.isEmpty ? nil : $0 } ?? camp.fee.displayName
            rows.append(Row(title: "Cost", detail: camp.type == .nzmca ? "Members only" : cost))
            let rules = place.campRules + (place.campAdvisory.map { [$0] } ?? [])
            if !rules.isEmpty { rows.append(Row(title: "Rules", detail: rules.joined(separator: ", "))) }
        } else if let fuel = place.fuel {
            rows.append(Row(title: "Brand", detail: joined([place.brandOrKind, lowercasedLead(fuel.tier.displayName)])))
            if let diesel = place.dieselText { rows.append(Row(title: "Diesel", detail: diesel)) }
            if fuel.truckStop == true { rows.append(Row(title: "Check", detail: FuelInfo.truckStopCaveat)) }
            if let loggedDiesel {
                rows.append(Row(title: "Your last price", detail: DieselFormat.logged(loggedDiesel.centsPerLitre, at: loggedDiesel.loggedAt, now: now)))
            }
        } else if place.kind.isDiscovery {
            rows.append(Row(title: "What it is", detail: place.sight?.category ?? place.kind.displayName))
            if let summary = place.sight?.summary, !summary.isEmpty { rows.append(Row(title: "About", detail: summary)) }
        } else {
            let status = place.usableStatus(at: now)
            if status.tone(at: now) != .unknown {
                rows.append(Row(title: place.gym != nil ? "Member access" : "Hours", detail: Format.status(status, now: now)))
            }
            if let gym = place.gym {
                let chain = gym.chain.displayName
                rows.append(Row(title: "Gym", detail: gym.isSimplicity == true ? "\(chain) Simplicity" : chain))
            }
        }
        if let address = joinedAddress(place) { rows.append(Row(title: "Address", detail: address)) }
        return rows
    }

    /// "12 Lake Terrace, Taupō", or just the locality.
    private static func joinedAddress(_ place: Place) -> String? {
        let parts = [place.address, place.locality].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

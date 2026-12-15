import SallyCore
import SwiftUI

// MARK: - Actions

/// The quiet actions under the status: Save, Call, Website (or DOC page), Share and Read
/// more, only those the place has. None of them is flame: that is Directions.
struct DetailActions: View {
    let place: Place

    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        let saved = store.isSaved(place.id)
        HStack(spacing: Space.xs) {
            ActionTile(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark", isOn: saved) {
                Haptics.commit()
                withAnimation(Motion.change) { _ = store.toggleSaved(place.id) }
            }
            if let phone = place.phone, let url = Self.telURL(phone) {
                ActionTile("Call", systemImage: "phone.fill") { openURL(url) }
                    .accessibilityHint(phone)
            }
            if let website = place.website, let url = URL(string: website) {
                ActionTile(place.source == .doc ? "DOC page" : "Website", systemImage: "safari.fill") { openURL(url) }
                    .accessibilityHint(url.host() ?? website)
            }
            if let url = Self.shareURL(name: place.name, at: place.coordinate) {
                ShareTile(url: url, name: place.name)
            }
            if let url = place.sight?.wikipediaURL {
                ActionTile("Read more", systemImage: "book.fill") { openURL(url) }
                    .accessibilityLabel("Read more on Wikipedia")
            }
        }
    }

    static func telURL(_ phone: String) -> URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
    }

    /// An Apple Maps link to the exact point, with the name, for sharing.
    static func shareURL(name: String, at coordinate: Coordinate) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "ll", value: String(format: "%.6f,%.6f", coordinate.lat, coordinate.lon)),
            URLQueryItem(name: "q", value: name),
        ]
        return components?.url
    }
}

/// Share, set as an `ActionTile`.
struct ShareTile: View {
    let url: URL
    let name: String

    var body: some View {
        ShareLink(item: url, subject: Text(name), message: Text(name)) {
            ActionTileFace(title: "Share", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Share \(name)")
    }
}

// MARK: - The drive

/// The drive, in words. Many lookouts, caves and summits have no road to them, and Maps then
/// routes to the nearest road the long way round ("2 h 44" to a crater lake 18 km away). When
/// a Maps time for a thing worth seeing is more than three times Sally's own estimate and
/// over half an hour, Sally says "2 h 44 by road" with a winding-road pictogram, so the
/// number reads as the long way round, which is true either way.
struct DetailDrive: Hashable {
    let label: String
    let symbol: String

    init(_ drive: DriveTime, estimate: Int, isSight: Bool) {
        if isSight, !drive.isApproximate, estimate > 0, drive.minutes > 30, drive.minutes > estimate * 3 {
            label = "\(Format.duration(minutes: drive.minutes)) by road"
            symbol = "point.topleft.down.to.point.bottomright.curvepath"
        } else {
            label = drive.label
            symbol = "car.fill"
        }
    }
}

// MARK: - Figures

/// What a detail says about a walk, a camp or a station, split by kind of fact: real
/// numbers (time, length, nights, sites, a price) are set large as figures; everything
/// else is a plain row that reads label first, then value.
struct DetailFacts {
    var figures: [FigureGrid.Cell] = []
    var rows: [FactList.Fact] = []
    var isEmpty: Bool { figures.isEmpty && rows.isEmpty }
}

/// A walk's time and length as figures; route, grade and dogs as rows.
enum WalkFigures {
    static func facts(_ walk: WalkInfo) -> DetailFacts {
        var facts = DetailFacts()
        if let duration = walk.durationSummary, walk.minMinutes != nil || walk.minDays != nil {
            facts.figures.append(.init(symbol: "clock", title: "Time", value: duration))
        }
        if let distance = walk.distanceText {
            facts.figures.append(.init(symbol: "ruler", title: "Length", value: distance))
        }
        if let route = walk.route {
            facts.rows.append(.init(symbol: "arrow.triangle.swap", title: "Route", value: route.displayName))
        }
        if let grade = walk.difficulty {
            let hardest = walk.maxDifficulty.flatMap { $0 != grade ? ", parts \($0.displayName.lowercased())" : nil } ?? ""
            facts.rows.append(.init(symbol: "figure.hiking", title: "Grade", value: grade.displayName + hardest))
        }
        if let dogs = walk.dogs {
            facts.rows.append(.init(symbol: "dog.fill", title: "Dogs", value: dogs.rowValue))
        }
        return facts
    }

    /// DOC's own wording when it gives no time Sally can read.
    static func footnote(_ walk: WalkInfo) -> String? {
        guard let text = walk.durationText, walk.minMinutes == nil, walk.minDays == nil else { return nil }
        return "DOC says: \(text)"
    }
}

private extension DogAccess {
    var rowValue: String {
        switch self {
        case .no: "Not allowed"
        case .onLeash: "Allowed on a leash"
        case .underControl: "Allowed under control"
        case .permitOnly: "Only with a permit"
        }
    }
}

/// A camp's nights, sites and any price as figures; cost words and booking as rows.
enum CampFigures {
    static func facts(_ camp: CampInfo) -> DetailFacts {
        var facts = DetailFacts()
        let cost = camp.fee == .unknown && camp.costWord == Fee.unknown.displayName.lowercased()
            ? "Not known, check on site" : Phrase.capitalisedLead(camp.costWord)
        if cost.contains(where: \.isNumber) {
            facts.figures.append(.init(symbol: "dollarsign.circle", title: "Cost", value: cost))
        } else {
            facts.rows.append(.init(symbol: "dollarsign.circle", title: "Cost", value: cost))
        }
        if let nights = camp.maxStayNights {
            facts.figures.append(.init(symbol: "moon", title: "Longest stay", value: nights == 1 ? "1 night" : "\(nights) nights"))
        }
        if let sites = camp.sites {
            facts.figures.append(.init(symbol: "square.grid.2x2", title: "Sites", value: sites.formatted()))
        }
        switch camp.bookingRequired {
        case true?: facts.rows.append(.init(symbol: "calendar", title: "Booking", value: "Book ahead"))
        case false?: facts.rows.append(.init(symbol: "calendar", title: "Booking", value: "Not needed, first come, first served"))
        case nil: break
        }
        return facts
    }
}

/// A fuel station's diesel, brand and paying, as rows: none of them is a number.
enum FuelFigures {
    static func facts(_ place: Place) -> DetailFacts {
        var facts = DetailFacts()
        switch place.fuel?.diesel {
        case true?: facts.rows.append(.init(symbol: "fuelpump", title: "Diesel", value: "Sold here"))
        case false?: facts.rows.append(.init(symbol: "fuelpump", title: "Diesel", value: "Not sold here"))
        case nil: facts.rows.append(.init(symbol: "fuelpump", title: "Diesel", value: "Not known, the map data does not say"))
        }
        if let fuel = place.fuel {
            let tier = fuel.tier.displayName.lowercased()
            let brand = place.brand.map { "\($0), a \(tier)" } ?? Phrase.capitalisedLead(tier)
            facts.rows.append(.init(symbol: "tag", title: "Brand", value: brand))
            switch fuel.unmanned {
            case true?: facts.rows.append(.init(symbol: "creditcard", title: "Paying", value: "At the pump, unmanned"))
            case false?: facts.rows.append(.init(symbol: "storefront", title: "Paying", value: "Staffed, with a shop"))
            case nil: break
            }
        }
        return facts
    }
}

// MARK: - The light

/// Sun times at the place itself, and what they mean for this kind of stop: when it gets
/// dark at a camp, the sunset at a lookout, when to start a walk to finish in daylight.
enum DetailLight {
    static func facts(for place: Place, now: Date, origin: Coordinate?) -> [FactList.Fact] {
        let outdoors = place.kind.isDiscovery && !place.isIndoorSight
        guard outdoors || place.kind == .camp, let today = Sun.times(on: now, at: place.coordinate) else { return [] }
        let isNight = now >= today.dusk
        let sun = isNight ? (Sun.times(on: now.addingTimeInterval(86_400), at: place.coordinate) ?? today) : today
        if place.kind == .camp {
            return [.init(
                symbol: "moon.stars",
                title: isNight ? "Tomorrow" : "Tonight",
                value: "Sunset \(Format.time(sun.sunset)), dark by \(Format.time(sun.dusk))"
            )]
        }
        let day = isNight ? "Tomorrow" : (now < today.sunrise ? "This morning" : "Today")
        var facts: [FactList.Fact] = [.init(
            symbol: "sun.horizon",
            title: day,
            value: "Sunrise \(Format.time(sun.sunrise)), sunset \(Format.time(sun.sunset)), dark by \(Format.time(sun.dusk))"
        )]
        if place.kind == .walk, let minutes = place.walkMinutesThereAndBack {
            let drive = origin.map { DriveTime.estimate(from: $0, to: place.coordinate).minutes } ?? 0
            let latestStart = sun.dusk.addingTimeInterval(-Double(minutes) * 60)
            let oneWay = place.sight?.walk?.route == .oneWay
            let span = "\(Format.span(minutes: minutes))\(oneWay ? " there and back" : "")"
            let value: String
            if isNight || now < today.sunrise {
                value = "Walking it takes about \(span). Start by \(Format.time(latestStart)) to finish in daylight."
            } else if now.addingTimeInterval(Double(drive) * 60) <= latestStart {
                value = "Start by \(Format.time(latestStart)) to finish in daylight. Walking it takes about \(span)."
            } else {
                let tomorrow = Sun.times(on: now.addingTimeInterval(86_400), at: place.coordinate)
                let light = tomorrow.map { " Tomorrow it is light from \(Format.time($0.sunrise))." } ?? ""
                value = "Too late to start today: it takes about \(span).\(light)"
            }
            facts.append(.init(symbol: "figure.hiking", title: "Daylight for the walk", value: value))
        }
        return facts
    }
}

// MARK: - Nearby

/// What is around a place that fits it: near a camp, what to see; near anything else, where
/// to sleep. Distances are from the place, not from Malin.
enum DetailNearby {
    struct Group {
        let title: String
        let hits: [PlaceHit]
    }

    /// Camps within this reach count as "nearby" a place.
    static let sleepRadius: Double = 40_000
    /// Things worth seeing within this reach of a camp.
    static let seeRadius: Double = 30_000

    static func group(for place: Place, catalog: PlaceCatalog, profile: TravelProfile) -> Group {
        if place.kind == .camp {
            let hits = catalog.discover(near: place.coordinate, within: seeRadius, limit: 5)
                .filter { $0.place.id != place.id }
            return Group(title: "Worth seeing nearby", hits: Array(hits.prefix(4)))
        }
        return sleep(near: place.coordinate, excluding: place.id, catalog: catalog, profile: profile)
    }

    static func sleep(near coordinate: Coordinate, excluding id: String? = nil, catalog: PlaceCatalog, profile: TravelProfile) -> Group {
        let hits = catalog.answers(for: .sleep, near: coordinate, profile: profile, limit: 4, within: sleepRadius)
            .filter { $0.place.id != id }
        return Group(title: "Places to sleep nearby", hits: Array(hits.prefix(3)))
    }
}

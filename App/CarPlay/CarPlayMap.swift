import Foundation
import SallyCore

// The car's Map tab as plain values, like `CarPlayContent`: a `CarPlayInput` goes in, the
// pins and what the map says come out. `CarPlayMapRenderer` turns them into a
// `CPPointOfInterestTemplate`; the unit tests read them directly.
//
// The fueling entitlement allows the point-of-interest template, whose map is the system's
// (Apple's), never a map Sally draws. A map that is a tab's root shows no buttons, so there is
// no lens to switch: the car's map is Today on a map. The best of each need, tonight's camp and
// the day's ideas, then the next best of each need, twelve pins at most. Moved away from the
// van, the needs rank from the middle of the map and the best things to see there stand in for
// the ideas, which belong to where the van is.

/// One place standing on the car's map.
nonisolated struct CarPlayPin: Hashable, Sendable {
    /// Stable while the van moves, for keeping the selection: "place:<id>", or a saved pin's id.
    var id: String
    var coordinate: Coordinate
    var title: String
    /// What it is for and how far from the van: "Shower, 250 m", "Sleep, 2.6 km, free".
    var subtitle: String?
    /// The one useful thing after that: "Open 24 hours", "Check the signs on site". A camp's
    /// legal line gets this line to itself, so the panel never cuts it off.
    var summary: String?
    var artwork: CarPlayArtwork
    /// The pin while it is chosen: flame, the map's one selected colour.
    var selectedArtwork: CarPlayArtwork
    /// Where Directions goes. Nil for a pin with nowhere to go.
    var destination: CarPlayDestination?
}

/// What the car's map shows at one moment.
nonisolated struct CarPlayMap: Hashable, Sendable {
    /// Over the list of pins: where they are ("Near Taupō"), or why there are none.
    var title: String
    /// In the order the panel lists them, at most `CarPlayMapContent.maximumPins`.
    var pins: [CarPlayPin] = []
}

/// What the car's map was moved to, in plain numbers (`MKCoordinateRegion` without MapKit).
nonisolated struct CarPlayMapRegion: Hashable, Sendable {
    var center: Coordinate
    var latitudeDelta: Double
    var longitudeDelta: Double

    func contains(_ coordinate: Coordinate) -> Bool {
        abs(coordinate.lat - center.lat) <= latitudeDelta / 2
            && abs(Self.wrapped(coordinate.lon - center.lon)) <= longitudeDelta / 2
    }

    /// A longitude difference folded into -180...180, so the dateline is no edge.
    static func wrapped(_ degrees: Double) -> Double {
        var d = degrees.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}

nonisolated enum CarPlayMapContent {
    /// The template shows at most twelve (`CPPointOfInterestTemplate`).
    static let maximumPins = 12
    /// Things to see that stand in for the ideas once the map has moved away from the van.
    static let maximumSights = 5
    /// How far things to see are looked for around the middle of the map: the phone's See lens.
    static let sightsReach = 120_000.0

    static func map(_ input: CarPlayInput) -> CarPlayMap {
        guard input.status == .ready else {
            return CarPlayMap(title: CarPlayContent.statusList(input.status).emptyTitle ?? "")
        }
        let needs: [Essential: [PlaceHit]]
        let sights: [PlaceHit]
        let title: String
        if let anchor = input.map.anchor {
            guard let around = input.map.around else {
                return CarPlayMap(title: CarPlayContent.statusList(.readingData).emptyTitle ?? "")
            }
            (needs, sights) = (around.needs, around.sights)
            title = anchor.town.map { "Around \($0)" } ?? "Around here"
        } else {
            (needs, sights) = (input.answers, [])
            title = CarPlayContent.areaHeader(input.area) ?? "Nearby"
        }

        var pins = PinList()
        for essential in Essential.allCases {
            if let hit = needs[essential]?.first { pins.add(needPin(essential, hit.place, input)) }
        }
        if input.map.anchor == nil {
            let camp = CarPlayContent.tonightCamp(input.ideas.ideas)
            if let camp, let pin = tonightPin(camp, input) { pins.addTonight(pin) }
            for idea in input.ideas.ideas.prefix(CarPlayContent.maximumIdeas) where idea.id != camp?.ideaID {
                if let pin = ideaPin(idea, input) { pins.add(pin) }
            }
        } else {
            for hit in sights.prefix(maximumSights) { pins.add(sightPin(hit.place, input)) }
        }
        // The next best of each need, a round at a time, until the map is full.
        var depth = 1
        while pins.count < maximumPins, Essential.allCases.contains(where: { (needs[$0]?.count ?? 0) > depth }) {
            for essential in Essential.allCases {
                if let list = needs[essential], list.indices.contains(depth) { pins.add(needPin(essential, list[depth].place, input)) }
            }
            depth += 1
        }

        guard !pins.pins.isEmpty else { return CarPlayMap(title: Essential.nothingNearby) }
        return CarPlayMap(title: title, pins: Array(pins.pins.prefix(maximumPins)))
    }

    // MARK: Pins

    /// Pins in order, each place once.
    private struct PinList {
        var pins: [CarPlayPin] = []
        var count: Int { pins.count }

        mutating func add(_ pin: CarPlayPin) {
            guard !pins.contains(where: { $0.id == pin.id }) else { return }
            pins.append(pin)
        }

        /// Tonight's camp on its sunlight spot, as Today shows it. When it is also the best
        /// place to sleep, that pin becomes tonight's.
        mutating func addTonight(_ pin: CarPlayPin) {
            if let index = pins.firstIndex(where: { $0.id == pin.id }) {
                pins[index] = pin
            } else {
                pins.append(pin)
            }
        }
    }

    /// The best answer for a need, on the need's spot as Today's row has it:
    /// "Snap Fitness Te Aro" over "Shower, 250 m" and "Open 24 hours".
    static func needPin(_ essential: Essential, _ place: Place, _ input: CarPlayInput) -> CarPlayPin {
        let words = facts(for: place, now: input.now)
        let meters = input.origin.map { Geo.distance($0, place.coordinate) }
        return CarPlayPin(
            id: id(place),
            coordinate: place.coordinate,
            title: CarPlayContent.shortName(place),
            subtitle: CarPlayContent.joined([essential.title, meters.map(Format.distance), words.alongside]),
            summary: words.summary,
            artwork: .spot(symbol: essential.symbolName),
            selectedArtwork: .selected(symbol: essential.symbolName),
            destination: .place(place, distanceMeters: meters ?? 0)
        )
    }

    /// Where to sleep tonight, as Today's Tonight row has it, on a sunlight spot.
    static func tonightPin(
        _ camp: (ideaID: String?, step: DayIdea.Step, isApproximate: Bool), _ input: CarPlayInput
    ) -> CarPlayPin? {
        let step = camp.step
        let place = step.placeID.flatMap { input.ideas.places[$0] }
        let saved = step.savedID.flatMap { input.ideas.saved[$0] }
        guard let pinID = place.map(id) ?? saved?.id else { return nil }
        let meters = input.origin.map { Geo.distance($0, step.coordinate) }
        let words: (alongside: String?, summary: String?) = place.map { facts(for: $0, now: input.now) }
            ?? (nil, CarPlayContent.joined([step.detail, step.advisory.map(CarPlayContent.lowercasedLead)]))
        let symbol = place?.symbolName ?? PlaceKind.camp.symbolName
        return CarPlayPin(
            id: pinID,
            coordinate: step.coordinate,
            title: step.name,
            subtitle: CarPlayContent.joined([
                "Tonight", meters.map { CarPlayContent.distance($0, approximate: camp.isApproximate) }, words.alongside,
            ]),
            summary: words.summary.flatMap { $0.isEmpty ? nil : $0 },
            artwork: .lamp(symbol: symbol),
            selectedArtwork: .selected(symbol: symbol),
            destination: CarPlayContent.destination(place: place, saved: saved, origin: input.origin)
        )
    }

    /// One of the day's ideas, by its place's name: "Huka Falls" over "Waterfall, 4.2 km" and
    /// the list it is on, or what is notable about it.
    static func ideaPin(_ idea: DayIdea, _ input: CarPlayInput) -> CarPlayPin? {
        let place = idea.hero.placeID.flatMap { input.ideas.places[$0] }
        let saved = idea.hero.savedID.flatMap { input.ideas.saved[$0] }
        guard let pinID = place.map(id) ?? saved?.id else { return nil }
        let meters = input.origin.map { Geo.distance($0, idea.hero.coordinate) }
        let isPin = idea.kindLabel == DayIdea.savedPlaceLabel
        let symbol = place.map(symbol(for:)) ?? saved?.symbol ?? idea.hero.kind?.symbolName ?? "mappin"
        let summary = idea.listName.flatMap { $0.isEmpty ? nil : $0 }
            ?? place?.discoveryFact.map(Phrase.capitalisedLead)
            ?? saved?.subtitle
        return CarPlayPin(
            id: pinID,
            coordinate: idea.hero.coordinate,
            title: place?.name ?? saved?.name ?? idea.posterTitle,
            subtitle: CarPlayContent.joined([
                isPin ? nil : idea.kindLabel,
                meters.map { CarPlayContent.distance($0, approximate: idea.hero.isApproximate) },
            ]),
            summary: summary,
            artwork: .spot(symbol: symbol),
            selectedArtwork: .selected(symbol: symbol),
            destination: CarPlayContent.destination(place: place, saved: saved, origin: input.origin)
        )
    }

    /// Something worth seeing near where the map was moved: "Huka Falls" over "Waterfall,
    /// 143 km" and what is notable about it.
    static func sightPin(_ place: Place, _ input: CarPlayInput) -> CarPlayPin {
        let meters = input.origin.map { Geo.distance($0, place.coordinate) }
        let symbol = symbol(for: place)
        return CarPlayPin(
            id: id(place),
            coordinate: place.coordinate,
            title: place.name,
            subtitle: CarPlayContent.joined([place.discoveryLabel, meters.map(Format.distance)]),
            summary: place.discoveryFact.map(Phrase.capitalisedLead),
            artwork: .spot(symbol: symbol),
            selectedArtwork: .selected(symbol: symbol),
            destination: .place(place, distanceMeters: meters ?? 0)
        )
    }

    /// A place's words for a pin, split so the panel's short lines keep what matters: a camp
    /// puts its cost beside the distance and gives the legal line, where its rules call for one,
    /// a line of its own; everything else has its one word (`CarPlayContent.qualifier`) below.
    static func facts(for place: Place, now: Date) -> (alongside: String?, summary: String?) {
        if let camp = place.camp {
            return (CarPlayContent.lowercasedLead(camp.shortCostAndType), place.campAdvisory.map(Phrase.capitalisedLead))
        }
        return (nil, CarPlayContent.qualifier(for: place, now: now))
    }

    private static func id(_ place: Place) -> String { "place:\(place.id)" }

    private static func symbol(for place: Place) -> String {
        place.kind.isDiscovery ? place.discoverySymbol : place.symbolName
    }

    // MARK: Around the middle of the map

    /// The needs ranked from `center` and the best things to see near it, for a map moved away
    /// from the van. Off the main thread: it reads only the catalog.
    @concurrent
    static func around(center: Coordinate, catalog: PlaceCatalog, profile: TravelProfile) async -> CarPlayInput.Map.Around {
        var needs: [Essential: [PlaceHit]] = [:]
        for essential in Essential.allCases {
            needs[essential] = catalog.answers(for: essential, near: center, profile: profile, limit: 3, within: nil)
        }
        let sights = catalog.discover(near: center, within: sightsReach, limit: maximumSights)
            .map { PlaceHit(place: $0.place, distanceMeters: $0.distanceMeters) }
        return CarPlayInput.Map.Around(needs: needs, sights: sights)
    }

    // MARK: Following

    /// Where the pins rank from after the car's map has moved to `region`: nil to follow the
    /// van, or a point he has moved the map to.
    ///
    /// - While the middle of the map is still among the pins, nothing changes. This is also
    ///   what keeps the template's own framing of new pins from moving them again.
    /// - With the van in view, the pins follow the van.
    /// - Moved away from the van, the pins rank from the middle of the map.
    static func anchor(
        after region: CarPlayMapRegion, current: Coordinate?, pins: [Coordinate], van: Coordinate?
    ) -> Coordinate? {
        if covers(pins, region.center) { return current }
        if let van, region.contains(van) { return nil }
        return region.center
    }

    /// Whether `point` lies within the box around `pins`, padded a little so a pin at the edge
    /// is inside it.
    static func covers(_ pins: [Coordinate], _ point: Coordinate) -> Bool {
        guard let first = pins.first else { return false }
        var south = first.lat, north = first.lat
        var west = 0.0, east = 0.0
        for pin in pins {
            south = min(south, pin.lat)
            north = max(north, pin.lat)
            let lon = CarPlayMapRegion.wrapped(pin.lon - first.lon)
            west = min(west, lon)
            east = max(east, lon)
        }
        let latPad = max((north - south) * 0.1, minimumPad)
        let lonPad = max((east - west) * 0.1, minimumPad)
        let lon = CarPlayMapRegion.wrapped(point.lon - first.lon)
        return point.lat >= south - latPad && point.lat <= north + latPad && lon >= west - lonPad && lon <= east + lonPad
    }

    /// About a kilometre: a single pin still covers the map framed on it.
    private static let minimumPad = 0.01
}

import Foundation
import SallyCore

// The van's power in the car: one row on Today, and the Power list it opens. Pure, like
// the rest of `CarPlayContent`: the same `PowerOutlook` the phone's glance and Power screen
// read goes in, so the car says what the phone says.

nonisolated extension CarPlayInput {
    /// What the car needs for power, when Malin has set it up on the phone.
    struct Power: Sendable {
        var outlook: PowerOutlook
        /// All the panels together, for the solar bar.
        var ratedWatts: Double
        /// The nearest gym he is a member of and the best camp with powered sites.
        var gym: PlaceHit?
        var site: PlaceHit?
    }
}

nonisolated extension CarPlayContent {
    /// Today's power row: the verdict over what was heard, "Solar 142 W, house full, River
    /// 64%", which fits the 45 characters a car row keeps. When a top-up is due it sits on a
    /// sunlight spot, as the phone's glance turns sunlight.
    static func powerItem(_ power: CarPlayInput.Power) -> CarPlayItem {
        let outlook = power.outlook
        let heard = joined([
            outlook.solarWatts.map { "Solar \(PowerFormat.power($0))" },
            outlook.houseSummary.map { "house \(lowercasedLead($0))" },
            outlook.river.map { "River \($0.percent)%" },
        ])
        let artwork: CarPlayArtwork = switch outlook.verdict {
        case .plugIn: .lamp(symbol: "powerplug.fill")
        case .chargeRiver: .lamp(symbol: PowerGlance.Face.battery(outlook.river?.percent ?? 0))
        case .fine, .unknown: .spot(symbol: (outlook.solarWatts ?? 0) > 0 ? "sun.max.fill" : "bolt.fill")
        }
        return CarPlayItem(
            text: outlook.headline,
            detail: heard.isEmpty ? "Sally hears the van when you're near it" : Phrase.capitalisedLead(heard),
            artwork: artwork,
            action: .power,
            showsDisclosure: true
        )
    }

    static let powerTitle = "Power"

    /// The Power screen, as rows with bars: under the verdict, the house battery, the River
    /// and the solar coming in, each with a bar under its row (the house's from its band when
    /// it is judged from the voltage, the River's from its percentage, the sun's against the
    /// panels' rating), then tomorrow's sun. Then where to top up, the one the verdict asks
    /// for first; choosing one starts directions, as everywhere in the car.
    static func power(_ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        guard input.status == .ready else { return statusList(input.status) }
        guard let power = input.power else {
            return CarPlayList(emptyTitle: "Power is not set up", emptySubtitle: "Set it up in Sally on your iPhone.")
        }
        let outlook = power.outlook
        var levels: [CarPlayItem] = []
        if let house = outlook.houseSummary {
            levels.append(CarPlayItem(
                text: "House battery",
                detail: joined([
                    house,
                    outlook.houseVolts.map(PowerFormat.volts),
                    outlook.houseDate.map { PowerFormat.age($0, now: input.now) },
                ]),
                artwork: .spot(symbol: "minus.plus.batteryblock.fill"),
                progress: outlook.houseFraction,
                informs: true
            ))
        }
        if let river = outlook.river {
            let flow: String? = if river.isCharging {
                "\(PowerFormat.power(river.wattsIn)) in"
            } else if river.wattsOut > 0 {
                "\(PowerFormat.power(river.wattsOut)) out"
            } else {
                nil
            }
            levels.append(CarPlayItem(
                text: "River",
                detail: joined(["\(river.percent)%", flow, PowerFormat.age(river.date, now: input.now)]),
                artwork: .spot(symbol: "battery.100percent.bolt"),
                progress: Double(river.percent) / 100,
                informs: true
            ))
        }
        if outlook.solarWatts != nil || outlook.restOfTodayWh != nil {
            levels.append(CarPlayItem(
                text: "Solar",
                detail: Phrase.capitalisedLead(joined([
                    outlook.solarWatts.map { "\(PowerFormat.power($0)) now" },
                    outlook.restOfTodayWh.map { "\(PowerFormat.energy($0)) to come" },
                ])),
                artwork: .spot(symbol: "sun.max.fill"),
                progress: outlook.solarWatts.map { power.ratedWatts > 0 ? min(1, Double($0) / power.ratedWatts) : 0 },
                informs: true
            ))
        }
        if let tomorrow = outlook.tomorrowWh {
            levels.append(CarPlayItem(
                text: "Tomorrow's sun", detail: "About \(PowerFormat.energy(tomorrow))",
                artwork: .spot(symbol: "sun.horizon.fill"), informs: true
            ))
        }

        var sections: [CarPlaySection]
        if levels.isEmpty {
            sections = [CarPlaySection(items: [
                CarPlayItem(text: outlook.headline, detail: "Sally hears the van when you're near it",
                            artwork: .spot(symbol: "bolt.fill"), informs: true),
            ])]
        } else {
            sections = [CarPlaySection(header: outlook.headline, items: levels)]
        }

        let places = outlook.verdict == .plugIn ? [power.site, power.gym] : [power.gym, power.site]
        let topUps = places.compactMap { $0 }.map { hit in
            CarPlayItem(
                text: hit.place.name,
                detail: joined([
                    Format.distance(hit.distanceMeters),
                    hit.place.kind == .gym ? "charge the River while you shower" : "powered sites",
                ]),
                artwork: tile(for: hit.place, photoIDs: input.photoIDs),
                action: .go(.place(hit.place, distanceMeters: hit.distanceMeters))
            )
        }
        if !topUps.isEmpty { sections.append(CarPlaySection(header: "Where to top up", items: topUps)) }
        return CarPlayList(sections: sections).limited(to: limits.capped())
    }
}

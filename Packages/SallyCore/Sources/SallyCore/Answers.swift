import Foundation

// MARK: - Answers

/// What Malin has and holds, which decides what counts as usable. Stored by the app.
public struct TravelProfile: Codable, Hashable, Sendable {
    public var snapMember: Bool
    public var cityFitnessMember: Bool
    /// CityFitness "Simplicity" studios need their own membership tier.
    public var simplicityAccess: Bool
    public var nzmcaMember: Bool
    /// The van is certified self-contained.
    public var selfContained: Bool
    /// Rank camps by cost as well as distance (see `CampRanking`), so a free site beats a
    /// paid one that is only a little closer. False ranks camps nearest first.
    public var preferFreeCamps: Bool

    public init(
        snapMember: Bool = true, cityFitnessMember: Bool = true, simplicityAccess: Bool = false,
        nzmcaMember: Bool = false, selfContained: Bool = false, preferFreeCamps: Bool = true
    ) {
        self.snapMember = snapMember
        self.cityFitnessMember = cityFitnessMember
        self.simplicityAccess = simplicityAccess
        self.nzmcaMember = nzmcaMember
        self.selfContained = selfContained
        self.preferFreeCamps = preferFreeCamps
    }

    private enum CodingKeys: String, CodingKey {
        case snapMember, cityFitnessMember, simplicityAccess, nzmcaMember, selfContained, preferFreeCamps
    }

    /// Decodes leniently: any missing key takes its default, so a profile stored by an older
    /// build (before `preferFreeCamps` existed, say) still decodes.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TravelProfile()
        snapMember = try c.decodeIfPresent(Bool.self, forKey: .snapMember) ?? d.snapMember
        cityFitnessMember = try c.decodeIfPresent(Bool.self, forKey: .cityFitnessMember) ?? d.cityFitnessMember
        simplicityAccess = try c.decodeIfPresent(Bool.self, forKey: .simplicityAccess) ?? d.simplicityAccess
        nzmcaMember = try c.decodeIfPresent(Bool.self, forKey: .nzmcaMember) ?? d.nzmcaMember
        selfContained = try c.decodeIfPresent(Bool.self, forKey: .selfContained) ?? d.selfContained
        preferFreeCamps = try c.decodeIfPresent(Bool.self, forKey: .preferFreeCamps) ?? d.preferFreeCamps
    }

    /// Whether this profile can use a place for its essential. Places of other kinds, and
    /// places with no gym, camp or fuel details where those decide it, follow the rules
    /// documented on `PlaceCatalog.answers(for:near:profile:limit:within:)`.
    public func canUse(_ place: Place) -> Bool {
        switch place.kind {
        case .gym:
            guard let gym = place.gym else { return false }
            switch gym.chain {
            case .snap: return snapMember
            case .cityFitness:
                if gym.isSimplicity == true { return simplicityAccess }
                return cityFitnessMember
            }
        case .camp:
            guard let camp = place.camp else { return true }
            if camp.type == .nzmca && !nzmcaMember { return false }
            if camp.selfContainedOnly == true && !selfContained { return false }
            return true
        case .fuel:
            return place.fuel?.diesel != false
        case .supermarket, .toilet, .shower, .dumpStation, .water:
            return true
        case .walk, .viewpoint, .waterfall, .hotPool, .beach, .swimming, .sight:
            // Nothing in the profile decides these; dog rules and fees are shown, not filtered.
            return true
        }
    }
}

/// How Sally orders diesel stations when there is no live price to go on.
///
/// Each station gets an effective distance: its real straight-line distance plus a handicap
/// for its brand's price tier. Stations are ranked by effective distance, so a discount
/// brand beats a dearer brand that is only a little closer, but a major brand next door
/// still beats a discount station a long way off. `PlaceHit.distanceMeters` is always the
/// real distance; the handicap only decides the order.
///
/// With the values below, a major brand must be more than 6 km closer than a discount brand
/// to rank ahead of it, and a standard brand more than 3 km closer. Roughly, 3 km of driving
/// costs about what one discount tier saves on a tank.
public enum DieselRanking {
    /// Handicap for discount brands (Gull, Waitomo, NPD, Allied, U-GO, PAK'nSAVE Fuel).
    public static let discountHandicapMeters: Double = 0
    /// Handicap for standard brands (G.A.S., Challenge, independents) and stations whose
    /// tier is unknown.
    public static let standardHandicapMeters: Double = 3_000
    /// Handicap for major brands (Z, BP, Mobil, Caltex).
    public static let majorHandicapMeters: Double = 6_000

    /// The handicap for a tier. Nil (no fuel details) counts as standard.
    public static func handicapMeters(for tier: FuelTier?) -> Double {
        switch tier {
        case .discount: discountHandicapMeters
        case .major: majorHandicapMeters
        case .standard, nil: standardHandicapMeters
        }
    }

    /// Real distance plus the tier handicap, in metres.
    public static func effectiveDistance(_ distanceMeters: Double, tier: FuelTier?) -> Double {
        distanceMeters + handicapMeters(for: tier)
    }
}

/// How Sally orders camps.
///
/// Like `DieselRanking`: each camp gets an effective distance and camps are ranked by it.
/// `PlaceHit.distanceMeters` stays the real distance.
///
/// With `TravelProfile.preferFreeCamps` on (the default) the effective distance is the road
/// distance (the straight legs through the passes, see `Landmass.drivingLegsMeters`) made
/// longer by what a camp is likely to cost: a share of the distance plus a fixed amount.
/// Malin's rule is that a free site outranks a paid one unless it is much further away, and
/// "much further" grows with the distance: straight lines underrate a winding road (from
/// Wellington the paid Catchpool site at 14 km is 40 minutes by road; free Ngatitoa Domain at
/// 22 km is 20 minutes on the motorway). So
/// - a paid DOC site or NZMCA park counts as 1.3 times as far plus 5 km,
/// - a camp whose fee is unknown 1.3 times plus 7 km,
/// - a holiday park or other paid camp 1.4 times plus 10 km,
/// - a free site as far as it is.
///
/// Places that let vans stay but are not campgrounds (`CampInfo.isMarginal`: a paid car park,
/// a motel with a few powered sites, a pub, a club, a showground) are real options but
/// marginal for sleeping, so they always carry the marginal handicap, whichever way the
/// profile ranks. With `preferFreeCamps` off, everything else is strictly nearest first, by
/// straight line, as before.
///
/// Everything here is offline and fixed for a place: a drive time fetched later never
/// changes the order.
public enum CampRanking {
    /// Free sites (freedom camping, free DOC sites), whatever their type.
    public static let freeHandicapMeters: Double = 0
    /// Paid DOC campsites and paid NZMCA parks: cheap, a few dollars to about $20 a night.
    public static let lowCostHandicapMeters: Double = 5_000
    /// Camps whose fee is unknown, and camps with no camp details.
    public static let unknownFeeHandicapMeters: Double = 7_000
    /// Every other paid camp: holiday parks and commercial campgrounds.
    public static let paidHandicapMeters: Double = 10_000
    /// Places that are not campgrounds and cost money or may (see `CampInfo.isMarginal`).
    public static let marginalHandicapMeters: Double = 25_000

    /// The share of the distance added for cost, by the same classes.
    public static let lowCostDistanceShare = 0.3
    public static let unknownFeeDistanceShare = 0.3
    public static let paidDistanceShare = 0.4

    /// Added to a camp no road reaches (another island) so it sinks below every camp that one
    /// does, without vanishing from the list.
    public static let noRoadPenaltyMeters: Double = 500_000

    /// The fixed cost handicap for a camp's details, used when free camps are preferred. Nil
    /// (no details) counts as fee unknown. Marginal places get `marginalHandicapMeters`.
    public static func handicapMeters(for camp: CampInfo?) -> Double {
        guard let camp else { return unknownFeeHandicapMeters }
        if camp.isMarginal { return marginalHandicapMeters }
        switch camp.fee {
        case .free: return freeHandicapMeters
        case .unknown: return unknownFeeHandicapMeters
        case .paid:
            switch camp.type {
            case .doc, .nzmca: return lowCostHandicapMeters
            case .freedom, .holidayPark, .other: return paidHandicapMeters
            }
        }
    }

    /// The share of the distance added for what a camp is likely to cost. Marginal places
    /// count as paid.
    public static func distanceShare(for camp: CampInfo?) -> Double {
        guard let camp else { return unknownFeeDistanceShare }
        if camp.isMarginal { return camp.fee == .free ? 0 : paidDistanceShare }
        switch camp.fee {
        case .free: return 0
        case .unknown: return unknownFeeDistanceShare
        case .paid:
            switch camp.type {
            case .doc, .nzmca: return lowCostDistanceShare
            case .freedom, .holidayPark, .other: return paidDistanceShare
            }
        }
    }

    /// A road distance made longer by the cost, in metres (free camps preferred).
    public static func effectiveDistance(_ distanceMeters: Double, camp: CampInfo?) -> Double {
        distanceMeters * (1 + distanceShare(for: camp)) + handicapMeters(for: camp)
    }

    /// The effective distance from an origin to a camp: over the road legs when a road joins
    /// them, else the straight line plus `noRoadPenaltyMeters`. Never less than the straight
    /// line.
    public static func effectiveDistance(from origin: Coordinate, to place: Place, straightMeters: Double) -> Double {
        let road = Landmass.drivingLegsMeters(from: origin, to: place.coordinate).map { max($0, straightMeters) }
            ?? straightMeters + noRoadPenaltyMeters
        return effectiveDistance(road, camp: place.camp)
    }

    /// Real distance plus only the marginal handicap, in metres: the order when free camps
    /// are not preferred ("nearest first"), which still puts a paid car park or a motel behind
    /// a campground a little further away.
    public static func nearestDistance(_ distanceMeters: Double, camp: CampInfo?) -> Double {
        distanceMeters + (camp?.isMarginal == true ? marginalHandicapMeters : 0)
    }
}

/// How Sally orders supermarkets.
///
/// Each shop gets an effective distance, its real distance plus a handicap for its range
/// (`SupermarketTier`), like `DieselRanking`. A full-range supermarket wins unless a smaller
/// one is much closer: a Four Square or a Metro must be more than 3 km closer to lead, and a
/// specialty shop (an Asian grocer, a refillery, an organic store, a clearance outlet) more
/// than 8 km closer. Everything stays in the list; the handicap only decides the order.
public enum FoodRanking {
    public static let fullRangeHandicapMeters: Double = 0
    /// Small-format chains (Four Square, Woolworths Metro, New World Metro, On the Spot),
    /// general independents, and supermarkets with no tier in the data.
    public static let smallFormatHandicapMeters: Double = 3_000
    public static let specialtyHandicapMeters: Double = 8_000

    /// The handicap for a supermarket's details. Nil counts as small format.
    public static func handicapMeters(for info: SupermarketInfo?) -> Double {
        switch info?.tier {
        case .fullRange: fullRangeHandicapMeters
        case .specialty: specialtyHandicapMeters
        case .smallFormat, nil: smallFormatHandicapMeters
        }
    }

    /// Real distance plus the range handicap, in metres.
    public static func effectiveDistance(_ distanceMeters: Double, supermarket: SupermarketInfo?) -> Double {
        distanceMeters + handicapMeters(for: supermarket)
    }
}

public extension PlaceCatalog {
    /// The ranked answer to one of the four questions: places Malin can actually use,
    /// best first.
    ///
    /// - shower: gyms of the chains he belongs to, nearest first.
    /// - sleep: camps. NZMCA parks only for members; sites marked self-contained-only are
    ///   left out unless the van is certified. With `profile.preferFreeCamps` (the default)
    ///   ranked by cost-weighted distance, otherwise nearest first; either way places that
    ///   are not campgrounds rank behind proper camps (see `CampRanking`).
    /// - food: supermarkets, full-range first unless a smaller shop is much closer (see
    ///   `FoodRanking`).
    /// - diesel: stations not known to lack diesel. A discount brand outranks a dearer
    ///   one that is only a little closer (see `DieselRanking`).
    ///
    /// `within` limits the real distance. `PlaceHit.distanceMeters` is always the real
    /// distance, whatever decided the order.
    func answers(
        for essential: Essential,
        near origin: Coordinate,
        profile: TravelProfile,
        limit: Int = 20,
        within: Double? = nil
    ) -> [PlaceHit] {
        switch essential {
        case .shower:
            return ranked([.gym], from: origin, limit: limit, within: within) { place, distance in
                profile.canUse(place) ? distance : nil
            }
        case .food:
            return ranked([.supermarket], from: origin, limit: limit, within: within) { place, distance in
                guard profile.canUse(place) else { return nil }
                return FoodRanking.effectiveDistance(distance, supermarket: place.supermarket)
            }
        case .sleep:
            return ranked([.camp], from: origin, limit: limit, within: within) { place, distance in
                guard profile.canUse(place) else { return nil }
                return profile.preferFreeCamps
                    ? CampRanking.effectiveDistance(from: origin, to: place, straightMeters: distance)
                    : CampRanking.nearestDistance(distance, camp: place.camp)
            }
        case .diesel:
            return ranked([.fuel], from: origin, limit: limit, within: within) { place, distance in
                guard profile.canUse(place) else { return nil }
                return DieselRanking.effectiveDistance(distance, tier: place.fuel?.tier)
            }
        }
    }

    /// The single best answer, or nil when there is none in range.
    func bestAnswer(
        for essential: Essential,
        near origin: Coordinate,
        profile: TravelProfile,
        within: Double? = nil
    ) -> PlaceHit? {
        answers(for: essential, near: origin, profile: profile, limit: 1, within: within).first
    }
}

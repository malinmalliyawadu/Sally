import SallyCore

/// Where to top up the van's power from here: the nearest gym he is a member of, where the
/// River charges while he showers, and the best camp with powered sites. Shared by the phone's
/// Power screen and the car's.
struct PowerTopUps: Equatable {
    var gym: PlaceHit?
    var site: PlaceHit?

    /// Both, the one the verdict asks for first: the powered site when it says plug in.
    func ordered(for verdict: PowerOutlook.Verdict) -> [PlaceHit] {
        (verdict == .plugIn ? [site, gym] : [gym, site]).compactMap { $0 }
    }
}

extension AppModel {
    /// The gym from the ranked shower answers, and the best camp with powered sites: from the
    /// ranked sleep answers (members only where that applies, closed seasons out), else the
    /// nearest camp within 60 km that lists power.
    func powerTopUps() -> PowerTopUps {
        let gym = answers(for: .shower).first { $0.place.kind == .gym }
        var site = answers(for: .sleep).first { $0.place.facilities.contains(.power) }
        if site == nil, let origin {
            site = catalog.nearest([.camp], to: origin, limit: 1, within: 60_000) { $0.facilities.contains(.power) }.first
        }
        return PowerTopUps(gym: gym, site: site)
    }
}

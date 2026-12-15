import SallyCore
import SwiftUI

/// Where things sit on a Today poster, worked out once per screen size so every page shares
/// one skyline and the swipe between them reads as one wall of posters.
///
/// Top to bottom: the status bar, the name (as big as the sky allows), the line under it, the
/// skyline at `horizon`, the near land, then the plan from `floor` down to the tab bar.
struct TodayLayout: Equatable {
    /// The whole poster, status bar and tab bar included.
    let size: CGSize
    /// The status bar.
    let top: CGFloat

    /// Gap between the status bar and the name.
    static let titleGap: CGFloat = Space.xs
    /// The line under the name and the page marks under that, with their gaps.
    static let underTitle: CGFloat = 6 + 22 + 12 + 6
    /// Least near land to show between the skyline and the plan, as a share of the height.
    static let leastLand: CGFloat = 0.1
    /// Room kept between the lowest title text and the bottom of the sky bands it reads on.
    static let titleClearance: CGFloat = 0.012

    var titleWidth: CGFloat { size.width - 2 * Space.screen }

    /// True while planning around a town: its line sits between Directions and the needs.
    var isPlanning = false

    /// How much of the foot of the poster a two-row plan, Directions, the needs and the tab
    /// bar take, and how much less a one-row plan takes. The art is composed for these, chosen
    /// from each idea's data, not for the plan's measured height, so every page draws once and
    /// swiping never redraws the land.
    static let twoRowPlanHeight: CGFloat = 428
    static let oneRowSaving: CGFloat = 86
    /// The planning line and its gap.
    static let planningLine: CGFloat = HitTarget.minimum + 2 * Space.xxs + Space.sm

    /// Where the plan begins, as a fraction of the height, for a plan of `rows` rows: the near
    /// hill, its road, Sally and the plants stand just above it.
    func floor(rows: Int) -> CGFloat {
        var plan = Self.twoRowPlanHeight - (rows < 2 ? Self.oneRowSaving : 0)
        if isPlanning { plan += Self.planningLine }
        return floor(planHeight: plan)
    }

    /// Where a plan `planHeight` tall (tab bar included) begins, as a fraction of the height.
    func floor(planHeight: CGFloat) -> CGFloat {
        1 - planHeight / size.height
    }

    /// The panel with the ways forward when there is no location yet, and the tab bar.
    static let noOriginPlanHeight: CGFloat = 252

    /// Where the skyline sits, as a fraction of the height: the same on every page whatever
    /// its plan, so titles keep one size rule and the wall reads as one set. Low enough to
    /// leave near land above a two-row plan, never above 0.42 so the sky stays a poster's sky.
    var horizon: CGFloat {
        let twoRowFloor = 1 - Self.twoRowPlanHeight / size.height
        return min(max(0.42, twoRowFloor - Self.leastLand), 0.5)
    }

    /// The tallest the name may set and still end in the sky bands that keep its contrast.
    var titleBudget: CGFloat {
        let skyBottom = (LandLight.titleZoneBottom(horizon: horizon) - Self.titleClearance) * size.height
        return max(60, skyBottom - top - Self.titleGap - Self.underTitle)
    }

    /// The largest size to set `name` at: one line can take the whole budget, two lines share it.
    func titleMaxSize(for name: String) -> CGFloat {
        let oneLine = min(116, titleBudget / PosterFit.leading)
        let fit = PosterFit.fit(name, width: titleWidth, maxSize: oneLine, maxLines: 2)
        guard fit.lines.count > 1 else { return oneLine }
        return min(oneLine, (titleBudget / (CGFloat(fit.lines.count) * PosterFit.leading)).rounded(.down))
    }
}

/// The light for a poster now, held for a quarter of an hour so the art is not redrawn every
/// time the clock ticks.
enum TodayLight {
    static func at(_ coordinate: Coordinate, date: Date) -> LandLight {
        let quarter: TimeInterval = 15 * 60
        let held = Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded(.down) * quarter)
        return LandLight(at: coordinate, date: held)
    }
}

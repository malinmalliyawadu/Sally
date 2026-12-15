import SallyCore
import SwiftUI

/// A place's own poster at the top of its detail: the land as seen from that spot, in the
/// light over it now. The skyline sits low, leaving the sky for the name.
struct DetailPoster: View {
    let id: String
    let name: String
    let coordinate: Coordinate
    let light: LandLight

    /// Where the skyline sits, as a fraction of the art's height.
    static let horizon: CGFloat = 0.7

    var body: some View {
        LandPoster(PosterSubject(id: id, name: name, coordinate: coordinate), light: light, horizon: Self.horizon)
    }

    /// The light for a poster drawn at `date`, held for a quarter of an hour so an open
    /// detail does not redraw its art every time its clock ticks.
    static func light(at coordinate: Coordinate, date: Date) -> LandLight {
        let quarter: TimeInterval = 15 * 60
        let held = Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / quarter).rounded(.down) * quarter)
        return LandLight(at: coordinate, date: held)
    }
}

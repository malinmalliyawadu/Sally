import SallyCore
import SwiftUI

/// One page of Today: the land around an idea in the light over it now, with its name set
/// across the sky and the drive under it. The plan sits over the foot of it (see `TodayView`).
///
/// While the pager moves, the art lags the page (`LandPoster`'s parallax), so the name, which
/// moves with the page, travels faster than the land behind it.
struct IdeaPoster: View {
    let subject: PosterSubject
    let title: String
    let line: String
    let light: LandLight
    let layout: TodayLayout
    /// Where the plan over this poster begins, as a fraction of the height.
    let floor: CGFloat
    let pageCount: Int
    let index: Int
    /// Plays the light coming up on this page.
    var rises = false
    /// Sally on the road into the poster: nil for none, 0 at the left edge, 1 parked.
    var van: Double?
    /// 0 hides the name and line, 1 shows them; for the arrival with the light.
    var arrival: CGFloat = 1

    @State private var shift: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            LandPoster(subject, light: light, horizon: layout.horizon, rises: rises, shift: shift, floor: floor, van: van)
                .frame(width: layout.size.width, height: layout.size.height)
            heading
                .padding(.top, layout.top + TodayLayout.titleGap)
                .padding(.horizontal, Space.screen)
                .opacity(arrival)
                .offset(y: (1 - arrival) * 14)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .scrollView(axis: .horizontal)).minX
        } action: { minX in
            shift = max(-1, min(1, -minX / max(layout.size.width, 1)))
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterTitle(title, width: layout.titleWidth, maxSize: layout.titleMaxSize(for: title))
                .foregroundStyle(light.titleInk)
            Text(line)
                .font(.title3.weight(.semibold))
                .foregroundStyle(light.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(height: 22, alignment: .leading)
            if pageCount > 1 {
                PageMarks(count: pageCount, current: index, ink: light.titleInk)
                    .padding(.top, 12)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// Where this poster is in the day's few: a solid bar for this one, rings for the rest, in the
/// title's ink so they read against the same sky.
struct PageMarks: View {
    let count: Int
    let current: Int
    let ink: Color

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                if i == current {
                    Capsule().fill(ink).frame(width: 22, height: 7)
                } else {
                    Capsule().strokeBorder(ink, lineWidth: 1.5).frame(width: 7, height: 7)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Idea \(current + 1) of \(count)")
    }
}

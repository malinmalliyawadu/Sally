import SwiftUI

/// A numbered step as a small route plate: ink sheeting, an inset keyline in the surface
/// colour, the number in Overpass. Steps stack down a dashed `VerticalRoadLine`, like
/// waypoints on a route.
///
/// ```swift
/// RouteMarker(number: 1)
/// ```
struct RouteMarker: View {
    let number: Int
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = 34 * min(scale, 1.4)
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.ink)
            RoundedRectangle(cornerRadius: Radius.concentric(8, inset: 3), style: .continuous)
                .strokeBorder(Color.surface, lineWidth: 1.5)
                .padding(3)
            Text("\(number)")
                .signFont(.label)
                .fontWeight(.heavy)
                .foregroundStyle(Color.surface)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The dashed centre line running down between route markers.
struct VerticalRoadLine: View {
    var color: Color = .inkFaint
    var thickness: CGFloat = 2

    var body: some View {
        Canvas { context, size in
            let dash: CGFloat = 6, gap: CGFloat = 6
            var y: CGFloat = 0
            while y < size.height {
                let rect = CGRect(x: (size.width - thickness) / 2, y: y, width: thickness, height: min(dash, size.height - y))
                context.fill(Path(rect), with: .color(color))
                y += dash + gap
            }
        }
        .frame(width: thickness)
        .accessibilityHidden(true)
    }
}

/// An indeterminate "working" line: the centre line streaming past as if driving, for work
/// that has no honest percentage (reading an export). Still under Reduce Motion.
struct DrivingRoad: View {
    var thickness: CGFloat = 4
    var color: Color = .ink

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let dash: CGFloat = 12, gap: CGFloat = 16, period = dash + gap
                let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                // 70 pt a second, right to left: the road comes towards the van.
                let shift = CGFloat((elapsed * 70).truncatingRemainder(dividingBy: Double(period)))
                var x = -shift
                while x < size.width {
                    let start = max(0, x), end = min(size.width, x + dash)
                    if end > start {
                        let rect = CGRect(x: start, y: (size.height - thickness) / 2, width: end - start, height: thickness)
                        context.fill(Path(rect), with: .color(color))
                    }
                    x += period
                }
            }
        }
        .frame(height: thickness)
        .accessibilityHidden(true)
    }
}

#Preview("Route markers") {
    VStack(alignment: .leading, spacing: 0) {
        RouteMarker(number: 1)
        VerticalRoadLine().frame(height: 40).padding(.leading, 16)
        RouteMarker(number: 2)
        DrivingRoad().padding(.top, 30)
    }
    .padding()
    .background(Color.surface)
}

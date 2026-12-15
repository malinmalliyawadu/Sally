import SwiftUI

/// The dashed centre line. Used as a divider and, with `split`, as a progress bar where the
/// dashes behind you are faint and the road ahead is bright (the daylight bar on Now).
///
/// Dashes are square-ended road markings, 3 parts paint to 4 parts gap, always whole dashes
/// so both ends of the line land on paint.
///
/// ```swift
/// RoadLine()                                  // divider
/// RoadLine(split: 0.4, thickness: 4)          // 40% travelled
/// ```
struct RoadLine: View {
    /// Fraction already travelled, 0...1, drawn in `behind`. Nil draws a plain line in `ahead`.
    var split: Double?
    var thickness: CGFloat = 2
    var dash: CGFloat = 12
    var gap: CGFloat = 16
    var ahead: Color = .inkSecondary
    var behind: Color = .inkFaint

    var body: some View {
        Canvas { context, size in
            let unit = dash + gap
            let count = max(1, Int(((size.width + gap) / unit).rounded(.down)))
            // Spread the leftover so the line starts and ends on a dash.
            let used = CGFloat(count) * dash + CGFloat(count - 1) * gap
            let stretch = count > 1 ? (size.width - used) / CGFloat(count - 1) : 0
            let splitX = split.map { size.width * CGFloat(min(max($0, 0), 1)) }
            for index in 0..<count {
                let x = CGFloat(index) * (unit + stretch)
                let rect = CGRect(x: x, y: (size.height - thickness) / 2, width: dash, height: thickness)
                guard let splitX else {
                    context.fill(Path(rect), with: .color(ahead))
                    continue
                }
                if rect.maxX <= splitX {
                    context.fill(Path(rect), with: .color(behind))
                } else if rect.minX >= splitX {
                    context.fill(Path(rect), with: .color(ahead))
                } else {
                    let left = CGRect(x: rect.minX, y: rect.minY, width: splitX - rect.minX, height: thickness)
                    let right = CGRect(x: splitX, y: rect.minY, width: rect.maxX - splitX, height: thickness)
                    context.fill(Path(left), with: .color(behind))
                    context.fill(Path(right), with: .color(ahead))
                }
            }
        }
        .frame(height: thickness)
        .accessibilityHidden(true)
    }
}

#Preview("Road lines") {
    VStack(spacing: 24) {
        RoadLine()
        RoadLine(split: 0.35, thickness: 4, ahead: .ink)
        RoadLine(split: 0.8, thickness: 4, ahead: .ink)
    }
    .padding()
    .background(Color.surface)
}

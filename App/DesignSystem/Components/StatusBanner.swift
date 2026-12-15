import SallyCore
import SwiftUI

/// The big status line at the top of a detail screen: "Open until 10 pm", "Closes in 25 min",
/// "Closed, opens 7 am". The same meaning as a `StatusPlate`, set large enough to read from
/// the driver's seat.
///
/// Closing soon is sunlight with ink words, closed is clay with paper words, open is a quiet
/// card with bush words. Always
/// an icon plus words. A `caption` line can follow the status ("Members get in any time").
///
/// ```swift
/// StatusBanner(kind: StatusPlate.kind(for: status, now: now), caption: "Staffed until 7 pm")
/// ```
struct StatusBanner: View {
    let kind: StatusPlate.Kind
    var caption: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        HStack(alignment: .center, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(StatusPlate(kind).text)
                    .lettering(.heading)
                    .fixedSize(horizontal: false, vertical: true)
                if let caption {
                    Text(caption)
                        .font(.subheadline)
                        .foregroundStyle(captionColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, Space.md)
        .padding(.vertical, 14)
        .background(background, in: shape)
        .overlay {
            if isQuiet { shape.strokeBorder(Color.rule, lineWidth: 1) }
        }
        .id(kind)
        .transition(.opacity)
        .animation(Motion.change, value: kind)
        .accessibilityElement(children: .combine)
    }

    private var isQuiet: Bool {
        switch kind {
        case .closesSoon, .closed: false
        default: true
        }
    }

    private var symbol: String {
        switch kind {
        case .open: "checkmark.circle.fill"
        case .closesSoon: "clock.badge.exclamationmark.fill"
        case .closed: "xmark.octagon.fill"
        case .membersOnly: "person.crop.square.filled.and.at.rectangle"
        case .selfContainedOnly: "drop.triangle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .unknown: "clock"
        }
    }

    private var background: Color {
        switch kind {
        case .closesSoon: .sunlight
        case .closed: .clay
        default: .panel
        }
    }

    private var foreground: Color {
        switch kind {
        case .closesSoon: .keyInk
        case .closed: .paper
        case .unknown: .textSecondary
        case .open: .textGood
        default: .textPrimary
        }
    }

    private var captionColor: Color {
        switch kind {
        case .closesSoon: .keyInk
        case .closed: .paper
        default: .textSecondary
        }
    }
}

#Preview("Status banners") {
    let now = Date()
    ScrollView {
        VStack(spacing: 12) {
            StatusBanner(kind: StatusPlate.kind(for: .alwaysOpen, now: now), caption: "Staffed until 7 pm")
            StatusBanner(kind: StatusPlate.kind(for: .open(closesAt: now.addingTimeInterval(1200)), now: now))
            StatusBanner(kind: StatusPlate.kind(for: .closed(opensAt: now.addingTimeInterval(9 * 3600)), now: now))
            StatusBanner(kind: .unknown)
        }
        .padding()
    }
    .background(Color.ground)
}

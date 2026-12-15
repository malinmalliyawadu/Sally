import SallyCore
import SwiftUI

/// The big status line at the top of a detail screen: "Open until 10 pm", "Closes in 25 min",
/// "Closed, opens 7 am". The same meaning as a `StatusPlate`, set large enough to read from
/// the driver's seat.
///
/// Closing soon is yellow sheeting with a black legend, closed is red with a white legend,
/// as real sign plates; open is a quiet card, so a screen of open places stays calm. Always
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
                    .signFont(.heading)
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
            if isQuiet { shape.strokeBorder(Color.hairline, lineWidth: 1) }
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
        case .open: "clock.fill"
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
        case .closesSoon: .signYellow
        case .closed: .signRed
        default: .surfaceRaised
        }
    }

    private var foreground: Color {
        switch kind {
        case .closesSoon: .signBlack
        case .closed: .signWhite
        case .unknown: .inkSecondary
        default: .ink
        }
    }

    private var captionColor: Color {
        switch kind {
        case .closesSoon: .signBlack
        case .closed: .signWhite
        default: .inkSecondary
        }
    }
}

/// A New Zealand warning sign in miniature: a yellow diamond with a black keyline and a black
/// legend. Used beside cautions such as "Check the signs on site".
struct CautionSign: View {
    var symbol: String = "exclamationmark"
    var side: CGFloat = 30

    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let s = side * min(scale, 1.4)
        ZStack {
            RoundedRectangle(cornerRadius: s * 0.14, style: .continuous)
                .fill(Color.signYellow)
                .overlay {
                    RoundedRectangle(cornerRadius: s * 0.1, style: .continuous)
                        .strokeBorder(Color.signBlack, lineWidth: max(1.25, s * 0.055))
                        .padding(s * 0.07)
                }
                .frame(width: s, height: s)
                .rotationEffect(.degrees(45))
            Image(systemName: symbol)
                .font(.system(size: s * 0.5, weight: .black))
                .foregroundStyle(Color.signBlack)
        }
        .frame(width: s * 1.42, height: s * 1.42)
        .accessibilityHidden(true)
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
            CautionSign()
        }
        .padding()
    }
    .background(Color.surface)
}

import SallyCore
import SwiftUI

/// A small status plate: open, closes soon, closed, members only. Always an icon plus words,
/// never colour alone. Yellow and red plates are real sign plates (flat sheeting, black or
/// white legend); open and unknown are quiet text, so a screen of open places stays calm.
///
/// ```swift
/// StatusPlate(status: place.openStatus(at: now), now: now)
/// StatusPlate(.membersOnly)
/// StatusPlate(status: status, now: now, context: .sign)   // on the green board
/// ```
/// Changes crossfade.
struct StatusPlate: View {
    enum Kind: Hashable {
        /// Open with plenty of time, or always open. Quiet text.
        case open(String)
        /// Closes within the hour. Yellow plate.
        case closesSoon(String)
        /// Closed. Red plate.
        case closed(String)
        /// Members only. Yellow plate.
        case membersOnly
        /// Certified self-contained vehicles only. Yellow plate.
        case selfContainedOnly
        /// Something to check before relying on the place, in the data's words: "Truck stop,
        /// check payment". Yellow plate.
        case caution(String)
        /// Hours not in the data. Quiet text.
        case unknown
    }

    /// Where the plate sits. Quiet kinds use the surface's secondary legend colour.
    enum Context {
        case surface
        case sign
    }

    let kind: Kind
    var context: Context = .surface

    init(_ kind: Kind, context: Context = .surface) {
        self.kind = kind
        self.context = context
    }

    /// Plate for an opening status. Wording is SallyCore's `Format.status`; the plate colour
    /// follows `OpenStatus.tone(at:)` (yellow within `OpenStatus.closingSoonMinutes`).
    init(status: OpenStatus, now: Date, context: Context = .surface) {
        self.init(Self.kind(for: status, now: now), context: context)
    }

    /// Plate for a place: member access for gyms, public hours otherwise.
    init(place: Place, now: Date, context: Context = .surface) {
        self.init(status: place.usableStatus(at: now), now: now, context: context)
    }

    static func kind(for status: OpenStatus, now: Date) -> Kind {
        let text = Format.status(status, now: now)
        switch status.tone(at: now) {
        case .open: return .open(text)
        case .closingSoon: return .closesSoon(text)
        case .closed: return .closed(text)
        case .unknown: return .unknown
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .imageScale(.small)
            Text(text)
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, isPlate ? 7 : 0)
        .padding(.vertical, isPlate ? 3 : 0)
        .background {
            if isPlate {
                RoundedRectangle(cornerRadius: Radius.plate, style: .continuous).fill(plateColor)
            }
        }
        .id(kind)
        .transition(.opacity)
        .animation(Motion.change, value: kind)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private var isPlate: Bool {
        switch kind {
        case .closesSoon, .closed, .membersOnly, .selfContainedOnly, .caution: true
        case .open, .unknown: false
        }
    }

    var text: String {
        switch kind {
        case .open(let s), .closesSoon(let s), .closed(let s), .caution(let s): s
        case .membersOnly: "Members only"
        case .selfContainedOnly: "Self-contained only"
        case .unknown: Format.status(.unknown, now: .now)
        }
    }

    private var symbol: String {
        switch kind {
        case .open: "clock"
        case .closesSoon: "clock.badge.exclamationmark.fill"
        case .closed: "xmark.octagon.fill"
        case .membersOnly: "person.crop.square.filled.and.at.rectangle"
        case .selfContainedOnly: "drop.triangle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .unknown: "clock"
        }
    }

    private var plateColor: Color {
        switch kind {
        case .closed: .signRed
        default: .signYellow
        }
    }

    private var foreground: Color {
        switch kind {
        case .closed: .signWhite
        case .closesSoon, .membersOnly, .selfContainedOnly, .caution: .signBlack
        case .open, .unknown:
            context == .sign ? .signGreenLegendSecondary : .inkSecondary
        }
    }
}

#Preview("Status plates") {
    let now = Date()
    VStack(alignment: .leading, spacing: 12) {
        StatusPlate(status: .alwaysOpen, now: now)
        StatusPlate(status: .open(closesAt: now.addingTimeInterval(3 * 3600)), now: now)
        StatusPlate(status: .open(closesAt: now.addingTimeInterval(1200)), now: now)
        StatusPlate(status: .closed(opensAt: now.addingTimeInterval(9 * 3600)), now: now)
        StatusPlate(.membersOnly)
        StatusPlate(.selfContainedOnly)
        StatusPlate(.unknown)
        StatusPlate(status: .alwaysOpen, now: now, context: .sign)
            .padding(8)
            .background(Color.signGreen)
    }
    .padding()
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.surface)
}

extension StatusPlate.Kind {
    /// The caution a place carries in the data, if any: a truck stop or card-fuel site.
    static func caution(for place: Place) -> StatusPlate.Kind? {
        place.fuel?.truckStop == true ? .caution(FuelInfo.truckStopCaveat) : nil
    }
}

import SallyCore
import SwiftUI

// Brown sheeting: New Zealand's scenic and DOC signs. Discover is the brown-sign tab the way
// Now is the green-sign tab, and the three sign colours keep their road meanings on one
// screen:
//
// - Brown says "worth seeing": the board, and the pictogram tile for a thing worth seeing.
// - Green says "go here, this far": the distance plate bolted to a brown board's row (which
//   is also its Go control), and the Directions button. As on a real NZ direction sign, where
//   a brown tourist panel sits inside or beside the green guide sign, the brown names the
//   attraction and the green carries the way and the distance.
// - Blue stays motorist services: his own pins (cafes, bars, places to eat) keep their
//   blue service tiles.

extension Color {
    /// Secondary legend on the brown board. A solid tint, not white at reduced opacity, so
    /// the sign stays flat sheeting.
    static let signBrownLegendSecondary = Color(hex: 0xDCCBB8)
    /// Divider rule between destinations on the brown board.
    static let signBrownRule = Color(hex: 0x8C6744)
}

/// Which sign a `SignBoard` is cut from.
enum SignSheeting: Sendable {
    /// Direction and distance: the green guide sign.
    case green
    /// Scenic and DOC: the brown tourist sign.
    case brown

    var fill: Color {
        switch self {
        case .green: .signGreen
        case .brown: .signBrown
        }
    }

    var rule: Color {
        switch self {
        case .green: .signGreenRule
        case .brown: .signBrownRule
        }
    }

    var legendSecondary: Color {
        switch self {
        case .green: .signGreenLegendSecondary
        case .brown: .signBrownLegendSecondary
        }
    }
}

/// A tourist-sign pictogram: brown square, white keyline inset with its own concentric radius,
/// white SF Symbol. The brown twin of `ServiceTile`, with the same sizes and geometry, for
/// things worth seeing.
///
/// ```swift
/// ScenicTile(symbol: place.discoverySymbol, size: .md)
/// ```
/// Decorative: it hides itself from VoiceOver, so the row it sits in must say what it is.
struct ScenicTile: View {
    let symbol: String
    var size: ServiceTile.Size = .sm

    @ScaledMetric private var scale: CGFloat = 1

    init(symbol: String, size: ServiceTile.Size = .sm) {
        self.symbol = symbol
        self.size = size
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: size.textStyle)
    }

    var body: some View {
        let factor = min(scale, 1.35)
        let side = size.side * factor
        let inset = size.keylineInset * factor
        let radius = size.radius * factor
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.signBrown)
            RoundedRectangle(cornerRadius: Radius.concentric(radius, inset: inset), style: .continuous)
                .strokeBorder(Color.signWhite, lineWidth: size.keylineWidth * factor)
                .padding(inset)
            Image(systemName: symbol)
                .font(.system(size: size.glyph * factor, weight: .bold))
                .foregroundStyle(Color.signWhite)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// The green distance plate on a brown board: "go here, this far" bolted to the attraction's
/// name, as NZ guide signs carry brown tourist panels. Flat green, white keyline, white
/// Overpass numeral with a small unit, and the turn arrow when the plate is the way to go.
///
/// ```swift
/// DistancePlate(meters: 4_500) { Directions.open(place) }   // Go control
/// DistancePlate(meters: 4_500)                              // plain plate, detail header
/// ```
struct DistancePlate: View {
    let meters: Double
    /// Shown as "about" above the numeral, for approximate positions.
    var isApproximate = false
    var placeName: String = ""
    var action: (() -> Void)?

    @ScaledMetric(relativeTo: .title3) private var minWidth: CGFloat = 70

    var body: some View {
        if let action {
            Button {
                Haptics.commit()
                action()
            } label: {
                plate(showsArrow: true)
            }
            .buttonStyle(PressableStyle(haptic: false))
            .accessibilityLabel("Directions to \(placeName), \(DistanceLegend.spoken(meters))")
            .accessibilityHint("Opens your maps app")
        } else {
            plate(showsArrow: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DistanceLegend.spoken(meters))
        }
    }

    private func plate(showsArrow: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let parts = Format.distanceParts(meters)
        return VStack(spacing: 1) {
            if showsArrow {
                Image(systemName: "arrow.turn.up.right")
                    .font(.system(size: 14, weight: .heavy))
                    .padding(.bottom, 1)
            } else if isApproximate {
                Text("about")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.signGreenLegendSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.hair) {
                Text(parts.value)
                    .signFont(.rowDistance)
                    .contentTransition(.numericText(value: meters))
                Text(parts.unit)
                    .signFont(.rowDistanceUnit)
                    .foregroundStyle(Color.signGreenLegendSecondary)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .foregroundStyle(Color.signWhite)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: minWidth, minHeight: HitTarget.minimum + 8)
        .background(Color.signGreen, in: shape)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.concentric(11, inset: 3), style: .continuous)
                .strokeBorder(Color.signWhite, lineWidth: 1.5)
                .padding(3)
        }
        .animation(Motion.numeral, value: parts.value)
        .contentShape(shape)
    }
}

#Preview("Scenic signs") {
    VStack(spacing: 16) {
        HStack(spacing: 16) {
            ScenicTile(symbol: "figure.hiking", size: .sm)
            ScenicTile(symbol: "water.waves", size: .md)
            ScenicTile(symbol: "binoculars.fill", size: .lg)
        }
        HStack {
            DistancePlate(meters: 4_500, placeName: "Huka Falls") {}
            DistancePlate(meters: 850)
        }
        .padding(12)
        .background(Color.signBrown)
    }
    .padding()
    .background(Color.surface)
}

/// The pictogram tile for a place: brown scenic for things worth seeing, blue service for
/// everything else. Blue is only ever a motorist service, so rows never pick a tile
/// themselves; they ask for the place's.
struct PlaceTile: View {
    let place: Place?
    /// For a pin with no place in the dataset: its list pictogram, on blue.
    var fallbackSymbol: String = "mappin"
    var size: ServiceTile.Size = .sm

    var body: some View {
        if let place, place.kind.isDiscovery {
            ScenicTile(symbol: place.discoverySymbol, size: size)
        } else {
            ServiceTile(symbol: place?.symbolName ?? fallbackSymbol, size: size)
        }
    }
}

extension PlaceTile {
    /// A saved thing: its place's tile, or its list pictogram for his own pins.
    init(item: SavedItem, size: ServiceTile.Size = .sm) {
        self.init(place: item.place, fallbackSymbol: item.symbol, size: size)
    }
}

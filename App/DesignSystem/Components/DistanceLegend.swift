import SallyCore
import SwiftUI

/// A distance as signs set it: big tabular numeral, small unit, baseline aligned, right
/// aligned in its column. The numeral rolls when the distance changes.
///
/// ```swift
/// DistanceLegend(meters: hit.distanceMeters)                 // board, white
/// DistanceLegend(meters: hit.distanceMeters, style: .row)    // list rows, ink
/// ```
struct DistanceLegend: View {
    enum Style {
        /// Sign board: 32 pt numeral, white legend.
        case board
        /// List rows on quiet surfaces: 20 pt numeral, ink.
        case row
    }

    let meters: Double
    var style: Style = .board

    var body: some View {
        let parts = Format.distanceParts(meters)
        HStack(alignment: .firstTextBaseline, spacing: style == .board ? 3 : Space.hair) {
            Text(parts.value)
                .signFont(style == .board ? .distance : .rowDistance)
                .contentTransition(.numericText(value: meters))
            Text(parts.unit)
                .signFont(style == .board ? .distanceUnit : .rowDistanceUnit)
                .foregroundStyle(unitColor)
        }
        .foregroundStyle(style == .board ? Color.signWhite : Color.ink)
        .lineLimit(1)
        .fixedSize()
        .animation(Motion.numeral, value: parts.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(meters))
    }

    private var unitColor: Color {
        style == .board ? .signGreenLegendSecondary : .inkSecondary
    }

    /// "2.4 kilometres", "850 metres".
    static func spoken(_ meters: Double) -> String {
        let parts = Format.distanceParts(meters)
        return "\(parts.value) \(parts.unit == "m" ? "metres" : "kilometres")"
    }
}

#Preview("Distance legends") {
    VStack(alignment: .trailing, spacing: 16) {
        DistanceLegend(meters: 850)
        DistanceLegend(meters: 2_400)
        DistanceLegend(meters: 128_000)
    }
    .padding(24)
    .background(Color.signGreen)
    .overlay(alignment: .bottom) {
        DistanceLegend(meters: 12_400, style: .row).offset(y: 40)
    }
    .padding(60)
}

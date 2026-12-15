import SallyCore
import SwiftUI

/// A distance: big tabular numeral, small unit, baseline aligned, right
/// aligned in its column. The numeral rolls when the distance changes.
///
/// ```swift
/// DistanceLegend(meters: hit.distanceMeters)                 // on ink, paper
/// DistanceLegend(meters: hit.distanceMeters, style: .row)    // list rows, ink
/// ```
struct DistanceLegend: View {
    enum Style {
        /// The lead panel: 30 pt numeral, paper on ink.
        case lead
        /// List rows on quiet surfaces: 21 pt numeral, ink.
        case row
    }

    let meters: Double
    var style: Style = .lead

    var body: some View {
        let parts = Format.distanceParts(meters)
        HStack(alignment: .firstTextBaseline, spacing: style == .lead ? 3 : Space.hair) {
            Text(parts.value)
                .lettering(style == .lead ? .distance : .rowDistance)
                .contentTransition(.numericText(value: meters))
            Text(parts.unit)
                .lettering(style == .lead ? .distanceUnit : .rowDistanceUnit)
                .foregroundStyle(unitColor)
        }
        .foregroundStyle(style == .lead ? Color.paper : Color.textPrimary)
        .lineLimit(1)
        .fixedSize()
        .animation(Motion.numeral, value: parts.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(meters))
    }

    private var unitColor: Color {
        style == .lead ? .paperDim : .textSecondary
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
    .background(Color.flame)
    .overlay(alignment: .bottom) {
        DistanceLegend(meters: 12_400, style: .row).offset(y: 40)
    }
    .padding(60)
}

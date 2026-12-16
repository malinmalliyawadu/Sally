import SallyCore
import SwiftUI

/// The van's power at a glance, as a glass capsule beside Directions on Today: the sun coming
/// in while it is ("142 W"), else the River's charge ("78%"), else the house battery in a word.
/// Sunlight glass when a top-up is due, showing the figure that calls for it. Opens the Power
/// screen.
///
/// ```swift
/// PowerGlance(face: .init(outlook: power.outlook(now: now), isSetUp: power.isSetUp)) { open() }
/// ```
struct PowerGlance: View {
    struct Face: Equatable {
        let symbol: String
        let figure: String?
        /// A top-up is due: the capsule lights.
        let isDue: Bool
        let spoken: String

        init(outlook: PowerOutlook, isSetUp: Bool) {
            guard isSetUp else {
                self.init(symbol: "bolt.fill", figure: nil, isDue: false, spoken: "Power. Set up the solar controller and the River")
                return
            }
            let solar = outlook.solarWatts.flatMap { $0 > 0 ? $0 : nil }
            switch outlook.verdict {
            case .plugIn:
                self.init(symbol: "powerplug.fill", figure: outlook.houseSummary, isDue: true,
                          spoken: "Power. \(outlook.headline). House battery \(outlook.houseSummary ?? "low")")
            case .chargeRiver:
                let percent = outlook.river?.percent ?? 0
                self.init(symbol: Self.battery(percent), figure: "\(percent)%", isDue: true,
                          spoken: "Power. \(outlook.headline). River at \(percent) percent")
            case .fine, .unknown:
                if let solar {
                    self.init(symbol: "sun.max.fill", figure: PowerFormat.power(solar), isDue: false,
                              spoken: "Power. Solar \(solar) watts. \(outlook.headline)")
                } else if let river = outlook.river {
                    self.init(symbol: Self.battery(river.percent), figure: "\(river.percent)%", isDue: false,
                              spoken: "Power. River at \(river.percent) percent. \(outlook.headline)")
                } else if let house = outlook.houseSummary {
                    self.init(symbol: "bolt.fill", figure: house, isDue: false,
                              spoken: "Power. House battery \(house). \(outlook.headline)")
                } else {
                    self.init(symbol: "bolt.fill", figure: nil, isDue: false, spoken: "Power. \(outlook.headline)")
                }
            }
        }

        init(symbol: String, figure: String?, isDue: Bool, spoken: String) {
            self.symbol = symbol
            self.figure = figure
            self.isDue = isDue
            self.spoken = spoken
        }

        /// The battery glyph nearest `percent`.
        nonisolated static func battery(_ percent: Int) -> String {
            switch percent {
            case 88...: "battery.100percent"
            case 63..<88: "battery.75percent"
            case 38..<63: "battery.50percent"
            case 13..<38: "battery.25percent"
            default: "battery.0percent"
            }
        }
    }

    let face: Face
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: face.symbol)
                    .font(.system(size: 17, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                if let figure = face.figure {
                    Text(figure)
                        .lettering(.label)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(face.isDue ? AnyShapeStyle(Color.keyInk) : AnyShapeStyle(.primary))
            .padding(.horizontal, face.figure == nil ? 0 : Space.md)
            .frame(minWidth: 46, minHeight: 46)
            .glassFace(face.isDue ? .sunlight : nil, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.glassPress)
        .fixedSize()
        .animation(Motion.change, value: face)
        .accessibilityLabel(face.spoken)
        .accessibilityHint("Shows solar and batteries")
    }
}

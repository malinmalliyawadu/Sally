import SallyCore
import SwiftUI

/// One battery on the Power screen: what it is, its level in a word or a figure, a flat bar,
/// and a quieter line with the figures behind it and how long ago it was heard.
private struct BatteryRow: View {
    let symbol: String
    let title: String
    let value: String?
    /// 0 to 1, or nil when the level is not known.
    let level: Double?
    let tone: Tone
    let detail: String

    enum Tone {
        case good, low, veryLow, quiet

        var fill: Color {
            switch self {
            case .good: .textGood
            case .low: .sunlight
            case .veryLow: .textBad
            case .quiet: .ruleStrong
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let value {
                    Text(value)
                        .lettering(.figure)
                        .foregroundStyle(Color.textPrimary)
                        .contentTransition(.numericText())
                }
            }
            if let level {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.rule)
                        Capsule().fill(tone.fill).frame(width: max(8, geo.size.width * min(1, max(0, level))))
                    }
                }
                .frame(height: 8)
                .padding(.leading, 28 + Space.sm)
                .animation(Motion.change, value: level)
                .accessibilityHidden(true)
            }
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 28 + Space.sm)
        }
        .padding(Space.md)
        .accessibilityElement(children: .combine)
    }
}

/// The house battery, as the Victron controller (or a battery monitor) reports it.
struct HouseBatteryRow: View {
    let outlook: PowerOutlook
    let heard: Date?
    let status: VictronListener.Status
    let hasKey: Bool
    let now: Date

    var body: some View {
        BatteryRow(symbol: "minus.plus.batteryblock.fill", title: "House battery", value: outlook.houseSummary,
                   level: outlook.houseFraction, tone: tone, detail: detail)
    }

    private var tone: BatteryRow.Tone {
        switch outlook.houseLevel {
        case .veryLow: .veryLow
        case .low: .low
        case .good, .full: .good
        case nil: .quiet
        }
    }

    private var detail: String {
        guard hasKey else { return "Add the solar controller's key in Set up." }
        guard outlook.house != nil, let heard else {
            switch status {
            case .bluetoothOff: return "Bluetooth is off. Turn it on to hear the solar controller."
            case .bluetoothDenied: return "Sally can't use Bluetooth. Allow it in Settings, Sally."
            case .wrongKey: return "A Victron controller is nearby, but the key doesn't match it. Check the key in Set up."
            default: return "Not heard lately. Sally hears the solar controller when you're near the van."
            }
        }
        var parts: [String] = []
        if let volts = outlook.houseVolts { parts.append(PowerFormat.volts(volts)) }
        switch outlook.house {
        case .resting:
            parts.append("judged from the voltage")
        case .charging, .topping:
            if let watts = outlook.solarWatts, watts > 0 { parts.append("\(PowerFormat.power(watts)) from the sun") }
        default:
            break
        }
        let figures = parts.joined(separator: ", ")
        let age = "Heard \(PowerFormat.age(heard, now: now))"
        return figures.isEmpty ? age + "." : "\(figures). \(age)."
    }
}

/// The River 2 Pro, as EcoFlow's cloud last reported it.
struct RiverRow: View {
    let river: RiverReading?
    let status: EcoFlowClient.Status
    let isSetUp: Bool
    let now: Date

    var body: some View {
        BatteryRow(symbol: "battery.100percent.bolt", title: "River 2 Pro", value: river.map { "\($0.percent)%" },
                   level: river.map { Double($0.percent) / 100 }, tone: tone, detail: detail)
    }

    private var tone: BatteryRow.Tone {
        guard let river else { return .quiet }
        if river.percent < 15 { return .veryLow }
        if river.percent < PowerOutlook.riverLowPercent { return .low }
        return .good
    }

    private var detail: String {
        guard isSetUp else { return "Add your EcoFlow developer keys in Set up." }
        var lines: [String] = []
        if let river {
            if river.isCharging {
                var text = "Charging at \(PowerFormat.power(river.wattsIn))"
                if let solar = river.solarWatts, solar > 0 { text += ", \(PowerFormat.power(solar)) of it solar" }
                if let full = river.minutesToFull { text += ", full in \(Format.span(minutes: full))" }
                lines.append(text + ".")
            } else if river.wattsOut > 0 {
                var text = "\(PowerFormat.power(river.wattsOut)) going out"
                if let empty = river.minutesToEmpty { text += ", about \(Format.span(minutes: empty)) left" }
                lines.append(text + ".")
            }
            lines.append("Heard \(PowerFormat.age(river.date, now: now)).")
        }
        switch status {
        case .connected(riverOnline: false):
            lines.append("The River isn't on Wi-Fi. Turn on your hotspot, or its Wi-Fi in the EcoFlow app.")
        case .refused(let words):
            lines.append("\(words). Check the keys in Set up.")
        case .noRiver:
            lines.append("Your EcoFlow account has no River on it.")
        case .offline where river == nil:
            lines.append("No signal. Sally asks EcoFlow again when there is.")
        case .connecting where river == nil:
            lines.append("Asking EcoFlow.")
        default:
            break
        }
        return lines.joined(separator: " ")
    }
}

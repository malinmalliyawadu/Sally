import SallyCore
import SwiftUI

/// The van's power: how much sun is coming in and still to come, whether to top up and where,
/// and the two batteries. Pushed from the glance beside Directions on Today.
///
/// Top to bottom: the sun on an ink panel (watts now, today's hours, so far, still to come,
/// tomorrow), the verdict, the nearest gym and powered site, then the house battery and the
/// River with how long ago each was heard.
struct PowerView: View {
    let open: (Place) -> Void
    let setUp: () -> Void

    @Environment(VanPower.self) private var power
    @Environment(AppModel.self) private var model
    @State private var now = AppClock.now

    var body: some View {
        let outlook = power.outlook(now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                // Only with something to say: watts from the controller or a forecast for today.
                if outlook.solarWatts != nil || power.forecast?.covers(now) == true {
                    SunPanel(outlook: outlook, forecast: power.forecast, array: power.array,
                             hasController: power.hasVictronKey, now: now, place: model.origin)
                }
                if power.isSetUp {
                    VerdictCard(outlook: outlook)
                    topUps(outlook)
                    batteries(outlook)
                } else {
                    EmptyState(
                        symbol: "bolt.batteryblock.fill", title: "Hear the van's power",
                        message: "Add the Victron solar controller's key and your EcoFlow keys, and Sally shows the sun coming in, both batteries, and when to top up.",
                        actionTitle: "Set up", action: setUp
                    )
                    .background(Color.panel, in: .rect(cornerRadius: Radius.card, style: .continuous))
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.xl)
        }
        .scrollContentBackground(.hidden)
        .softScrollEdges()
        .background(Color.ground)
        .contentMargins(.top, Space.xs, for: .scrollContent)
        .barTitle("Power")
        .toolbar {
            if power.isSetUp {
                ToolbarItem(placement: .primaryAction) {
                    Button("Set up", action: setUp)
                }
            }
        }
        .onAppear { power.watch() }
        .onDisappear { power.unwatch() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                now = AppClock.now
            }
        }
    }

    // MARK: Where to top up

    @ViewBuilder
    private func topUps(_ outlook: PowerOutlook) -> some View {
        // The one the verdict asks for leads.
        let hits = model.powerTopUps().ordered(for: outlook.verdict)
        if !hits.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                SectionHeader("Where to top up")
                Card {
                    ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                        if index > 0 { CardDivider() }
                        PlaceRow(hit: hit, now: now, detail: hit.place.kind == .gym ? "Charge the River while you shower" : "Powered sites") {
                            open(hit.place)
                        }
                    }
                }
            }
        }
    }

    // MARK: Batteries

    private func batteries(_ outlook: PowerOutlook) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader("Batteries")
            Card {
                HouseBatteryRow(outlook: outlook, heard: power.charger?.date ?? power.monitor?.date,
                                status: power.victron.status, hasKey: power.hasVictronKey, now: now)
                CardDivider(inset: Space.md)
                RiverRow(river: power.river, status: power.ecoFlow.status, isSetUp: power.ecoFlow.isSetUp, now: now)
            }
        }
    }
}

// MARK: - The sun

/// The sun on an ink panel, the one place in Sally where sunlight is the figure: watts coming
/// in now, today's hours as flat bars, then so far, still to come and tomorrow.
private struct SunPanel: View {
    let outlook: PowerOutlook
    let forecast: SolarForecast?
    let array: SolarArray
    let hasController: Bool
    let now: Date
    let place: Coordinate?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(figure)
                    .lettering(.display)
                    .foregroundStyle(Color.paper)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(line)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.paperDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if let forecast, forecast.covers(now) {
                SunHours(forecast: forecast, array: array, now: now, solarNow: outlook.solarWatts)
            }
            HStack(alignment: .top, spacing: Space.sm) {
                if let sofar = outlook.yieldTodayWh {
                    stat(PowerFormat.energy(sofar), "so far today")
                }
                if let rest = outlook.restOfTodayWh {
                    stat(PowerFormat.energy(rest), "still to come")
                }
                if let tomorrow = outlook.tomorrowWh {
                    stat(PowerFormat.energy(tomorrow), "tomorrow")
                }
            }
        }
        .padding(Space.md)
        .padding(.top, Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.keyInk, in: .rect(cornerRadius: Radius.panel, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .lettering(.figure)
                .foregroundStyle(Color.sunlight)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.footnote)
                .foregroundStyle(Color.paperDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Watts now when the controller is heard; else the sun still to come.
    private var figure: String {
        if let watts = outlook.solarWatts { return PowerFormat.power(watts) }
        return PowerFormat.energy(outlook.restOfTodayWh ?? 0)
    }

    private var line: String {
        if let watts = outlook.solarWatts {
            if watts == 0, let sunrise = nextSunrise { return "The sun is down. It's up again at \(Format.time(sunrise))." }
            return watts == 0 ? "Nothing coming in from the roof right now." : "Coming in from the roof now."
        }
        return hasController
            ? "Of sun still to come today. The controller hasn't been heard lately: Sally hears it when you're near the van."
            : "Of sun still to come today, from the forecast for your \(PowerFormat.power(Int(array.ratedWatts))) of panels."
    }

    /// The next sunrise after now, when it is dark.
    private var nextSunrise: Date? {
        guard let place else { return nil }
        if let today = Sun.times(on: now, at: place) {
            if now < today.sunrise { return today.sunrise }
            if now < today.sunset { return nil }
        }
        return Sun.times(on: now.addingTimeInterval(24 * 3600), at: place)?.sunrise
    }
}

/// Today's sun, hour by hour from 5 am to 9 pm, as the watts these panels should give. Hours
/// gone are dimmed; the hour now carries the watts the controller actually reports.
private struct SunHours: View {
    let forecast: SolarForecast
    let array: SolarArray
    let now: Date
    let solarNow: Int?

    private static let firstHour = 5
    private static let lastHour = 21
    private static let height: CGFloat = 76

    private struct Bar: Identifiable {
        let id: Int
        let start: Date
        let watts: Double
        let isPast: Bool
        let isNow: Bool
    }

    private var bars: [Bar] {
        let calendar = Calendar.newZealand
        let midnight = calendar.startOfDay(for: now)
        return (Self.firstHour..<Self.lastHour).compactMap { hour in
            let start = midnight.addingTimeInterval(Double(hour) * 3600)
            let watts = array.expectedWatts(forecast.hour(at: start.addingTimeInterval(1800))?.wattsPerSquareMetre ?? 0)
            let isNow = start <= now && now < start.addingTimeInterval(3600)
            return Bar(id: hour, start: start, watts: watts, isPast: start.addingTimeInterval(3600) <= now, isNow: isNow)
        }
    }

    var body: some View {
        let bars = bars
        let top = max(array.ratedWatts * 0.9, bars.map(\.watts).max() ?? 0, Double(solarNow ?? 0), 1)
        VStack(spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(bars) { bar in
                    ZStack(alignment: .bottom) {
                        Rectangle()
                            .fill(Color.keyInkRaised)
                            .frame(height: 2)
                        Rectangle()
                            .fill(bar.isPast ? Color.keyInkRule : Color.sunlight)
                            .frame(height: max(2, Self.height * bar.watts / top))
                            .clipShape(.rect(topLeadingRadius: 3, topTrailingRadius: 3))
                        if bar.isNow, let solarNow {
                            // What is really coming in, against what the forecast expects.
                            Rectangle()
                                .fill(Color.paper)
                                .frame(height: 3)
                                .offset(y: -max(0, Self.height * Double(solarNow) / top - 1.5))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.height, alignment: .bottom)
                    .overlay(alignment: .bottom) {
                        if bar.isNow {
                            Circle().fill(Color.paper).frame(width: 5, height: 5).offset(y: 9)
                        }
                    }
                }
            }
            // Each time sits centred under the start of its hour's bar.
            GeometryReader { geo in
                let slot = (geo.size.width + 3) / CGFloat(Self.lastHour - Self.firstHour)
                ForEach([6, 12, 18], id: \.self) { hour in
                    Text(Format.clock(minutesFromMidnight: hour * 60))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.paperDim)
                        .fixedSize()
                        .position(x: slot * CGFloat(hour - Self.firstHour) - 1.5, y: 8)
                }
            }
            .frame(height: 16)
            .padding(.top, Space.xxs)
        }
        .accessibilityElement()
        .accessibilityLabel(spoken(bars))
    }

    private func spoken(_ bars: [Bar]) -> String {
        guard let best = bars.max(by: { $0.watts < $1.watts }), best.watts > 0 else { return "No sun forecast today" }
        return "Today's sun peaks around \(Format.time(best.start)) at about \(Int(best.watts)) watts"
    }
}

// MARK: - The verdict

private struct VerdictCard: View {
    let outlook: PowerOutlook

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 30)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(outlook.headline)
                    .lettering(.heading)
                    .foregroundStyle(Color.textPrimary)
                Text(outlook.reason)
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.md)
        .background(Color.panel, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.rule, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch outlook.verdict {
        case .unknown: "antenna.radiowaves.left.and.right"
        case .fine: "checkmark.circle.fill"
        case .chargeRiver: "battery.25percent"
        case .plugIn: "powerplug.fill"
        }
    }

    private var tint: Color {
        switch outlook.verdict {
        case .unknown: .textSecondary
        case .fine: .textGood
        case .chargeRiver, .plugIn: .textBad
        }
    }
}

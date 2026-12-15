import SallyCore
import SwiftUI

/// Tonight: time until dark, a daylight bar drawn as the road's centre line (behind you is
/// faint, the road ahead is bright, a marker where you are now), and tonight's weather when
/// there is signal. Works offline; the weather simply is not shown.
struct TonightCard: View {
    let now: Date

    @Environment(AppModel.self) private var model
    @Environment(WeatherService.self) private var weather

    var body: some View {
        if let origin = model.origin {
            let sun = Sun.times(on: now, at: origin)
            let tonight = weather.tonight(near: origin)
            if sun != nil || tonight != nil {
                Card(padding: Space.md) {
                    VStack(alignment: .leading, spacing: Space.md) {
                        HStack(alignment: .top, spacing: Space.md) {
                            if let sun {
                                daylightHeadline(sun)
                            }
                            Spacer(minLength: 0)
                            if let tonight {
                                weatherSummary(tonight)
                            }
                        }
                        if let sun {
                            DaylightBar(sun: sun, now: now)
                        }
                    }
                }
                .task(id: roundedKey(origin)) {
                    await weather.refresh(near: origin)
                }
            } else {
                Color.clear.frame(height: 0)
                    .task(id: roundedKey(origin)) {
                        await weather.refresh(near: origin)
                    }
            }
        }
    }

    private func daylightHeadline(_ sun: SunTimes) -> some View {
        let words = TonightWords(sun, now: now)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Tonight")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.inkSecondary)
            Text(words.headline)
                .signFont(.figure)
                .foregroundStyle(Color.ink)
                .contentTransition(.numericText())
            Text(words.subline)
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func weatherSummary(_ tonight: WeatherService.Tonight) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: tonight.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.inkSecondary)
                Text("\(tonight.lowCelsius)°")
                    .signFont(.figure)
                    .foregroundStyle(Color.ink)
            }
            Text("Rain \(tonight.rainChance)%")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
            Text("Wind \(tonight.windKmh) km/h")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
        }
        .multilineTextAlignment(.trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tonight \(tonight.summary), low \(tonight.lowCelsius) degrees, rain chance \(tonight.rainChance) percent, wind \(tonight.windKmh) kilometres an hour")
    }

    private func roundedKey(_ c: Coordinate) -> String {
        String(format: "%.2f,%.2f", c.lat, c.lon)
    }
}

/// Sunrise to dark as a stretch of road. The marker is now.
private struct DaylightBar: View {
    let sun: SunTimes
    let now: Date

    var body: some View {
        let total = sun.dusk.timeIntervalSince(sun.sunrise)
        let progress = total > 0 ? min(max(now.timeIntervalSince(sun.sunrise) / total, 0), 1) : 0
        VStack(spacing: Space.xs) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    RoadLine(split: progress, thickness: 4, dash: 14, gap: 10, ahead: .ink, behind: .inkFaint)
                    if progress > 0 && progress < 1 {
                        Circle()
                            .fill(Color.ink)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Color.surfaceRaised, lineWidth: 2.5))
                            .offset(x: width * progress - 6)
                    }
                }
                .frame(height: 14)
            }
            .frame(height: 14)
            HStack {
                Text("Sunrise \(Format.time(sun.sunrise))")
                Spacer()
                Text("Dark \(Format.time(sun.dusk))")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.inkSecondary)
            .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daylight from \(Format.time(sun.sunrise)) to dark at \(Format.time(sun.dusk))")
    }
}

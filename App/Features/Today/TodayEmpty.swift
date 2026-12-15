import SallyCore
import SwiftUI

/// Today before Sally knows where she is: Aoraki in the light over it now, with the two ways
/// forward. Shown only once a first fix has had a moment to arrive, so launch does not flash
/// it on the way to the day's ideas.
struct NoOriginPoster: View {
    let layout: TodayLayout
    let chooseTown: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var patienceElapsed = false

    private static let aoraki = PosterSubject(
        id: "today:aoraki", name: "Aoraki / Mount Cook", coordinate: Coordinate(lat: -43.5950, lon: 170.1418)
    )

    var body: some View {
        let light = TodayLight.at(Self.aoraki.coordinate, date: AppClock.now)
        let stock: Panel<EmptyView>.Stock = light.isDark ? .paper : .ink
        ZStack(alignment: .bottom) {
            if waiting {
                FlatPoster(light: light, horizon: layout.horizon)
                    .ignoresSafeArea()
            } else {
                Color.clear
                    .background(alignment: .top) {
                        IdeaPoster(
                            subject: Self.aoraki, title: TodayView.posterName("Aoraki / Mount Cook"),
                            line: "The day's ideas start from where you are", light: light, layout: layout,
                            floor: layout.floor(planHeight: TodayLayout.noOriginPlanHeight),
                            pageCount: 1, index: 0
                        )
                        .ignoresSafeArea()
                    }
                    .transition(.opacity)
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(message)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Space.xs) {
                        if model.location.state != .restricted {
                            PanelButton(title: "Turn on location", stock: stock, isPrimary: true) { turnOn() }
                        }
                        PanelButton(title: "Choose a town", stock: stock, isPrimary: model.location.state == .restricted) {
                            chooseTown()
                        }
                    }
                }
                .foregroundStyle(stock.text)
                .padding(Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(stock.fill, in: .rect(cornerRadius: Radius.panel, style: .continuous))
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.sm)
                .artTypeLimit()
                .transition(.opacity)
            }
        }
        .animation(Motion.crossfade, value: waiting)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            patienceElapsed = true
        }
    }

    private var waiting: Bool {
        switch model.location.state {
        case .denied, .restricted, .unavailable: false
        case .idle, .awaitingPermission, .locating, .located: !patienceElapsed
        }
    }

    private var message: String {
        switch model.location.state {
        case .denied: "Location is off for Sally. Turn it on, or plan the day around a town."
        case .restricted: "Location is restricted on this iPhone. Plan the day around a town."
        case .awaitingPermission, .idle: "Let Sally use your location, or plan the day around a town."
        case .locating, .located, .unavailable: "Still looking for a fix. Ideas appear as soon as there is one, or plan around a town."
        }
    }

    private func turnOn() {
        if model.location.state == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        } else {
            model.location.start()
        }
    }
}

/// Today with a place but no ideas yet: the sky and land in the light now, as flat bands,
/// while the day's ideas are made. If there is nothing honest to offer, it says so and points
/// at Search.
struct QuietPoster: View {
    let layout: TodayLayout
    let origin: Coordinate?
    let now: Date
    let isReady: Bool
    /// The light to print in, when not the light at the origin now.
    var lightOverride: LandLight?
    let openNeed: (Essential) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        let light = lightOverride ?? origin.map { TodayLight.at($0, date: now) } ?? .typical(.day)
        let stock: Panel<EmptyView>.Stock = light.isDark ? .paper : .ink
        ZStack(alignment: .bottom) {
            FlatPoster(light: light, horizon: layout.horizon)
                .ignoresSafeArea()
            if isReady {
                VStack(spacing: Space.sm) {
                    Text("Nothing near enough to suggest today. Search has every place Sally knows.")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(stock.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.md)
                        .background(stock.fill, in: .rect(cornerRadius: Radius.panel, style: .continuous))
                    NeedsStrip(stock: stock, meters: { model.best(for: $0)?.distanceMeters }, action: openNeed)
                }
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.sm)
                .artTypeLimit()
                .transition(.opacity)
            }
        }
        .animation(Motion.crossfade, value: isReady)
    }
}

/// The poster's sky bands over its foreground ink, before there is art.
struct FlatPoster: View {
    let light: LandLight
    let horizon: CGFloat

    var body: some View {
        GeometryReader { geo in
            let inks = light.inks
            let sky = geo.size.height * horizon
            VStack(spacing: 0) {
                Rectangle().fill(inks.sky[0].color).frame(height: sky * CGFloat(LandInks.skyBandEdges.x))
                Rectangle().fill(inks.sky[1].color).frame(height: sky * CGFloat(LandInks.skyBandEdges.y - LandInks.skyBandEdges.x))
                Rectangle().fill(inks.sky[2].color).frame(height: sky * CGFloat(LandInks.skyBandEdges.z - LandInks.skyBandEdges.y))
                Rectangle().fill(inks.sky[3].color).frame(height: sky * CGFloat(1 - LandInks.skyBandEdges.z))
                Rectangle().fill(inks.foreground.color)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A glass capsule on a plan panel: sunlight glass on ink (or ink glass on paper) for the way
/// forward; the raised panel ink on ink, or clear glass on paper, for the other.
struct PanelButton: View {
    let title: String
    let stock: Panel<EmptyView>.Stock
    var isPrimary = false
    /// Sized to sit inside a line of the plan rather than under it.
    var isCompact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isCompact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(foreground)
                .padding(.horizontal, Space.md)
                .frame(maxWidth: .infinity, minHeight: isCompact ? HitTarget.minimum : 50)
                .glassFace(background, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.glassPress)
    }

    private var background: Color? {
        switch (stock, isPrimary) {
        case (.ink, true): .sunlight
        case (.ink, false): .keyInkRaised
        case (.paper, true): .keyInk
        case (.paper, false): nil
        }
    }

    private var foreground: Color {
        switch (stock, isPrimary) {
        case (.ink, true): .keyInk
        case (.ink, false): .paper
        case (.paper, true): .paper
        case (.paper, false): .keyInk
        }
    }
}

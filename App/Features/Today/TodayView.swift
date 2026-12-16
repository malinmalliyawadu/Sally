import SallyCore
import SwiftUI

/// What today could be. A few full-screen travel posters, one idea each, drawn from the real
/// shape of the land in the light over it now; swipe for the next. Over the foot of the art:
/// what to do there and where to sleep after, Directions, and the four needs.
///
/// The first time Today opens each day the light comes up: the poster starts in the light
/// before this one and the sun climbs to now, while Sally drives in and the name and plan
/// arrive with it. Once a day, skipped under Reduce Motion.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(ETAService.self) private var eta
    @Environment(VanPower.self) private var power
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var planner = DayPlanner.shared
    @State private var path: [TodayRoute] = []
    /// The idea on screen, by id.
    @State private var page: String?
    @State private var pendingPage = LaunchOptions.current.ideaPage
    @State private var now = AppClock.now
    @State private var settingsShown = false
    @State private var townsShown = false
    /// The light coming up: nil when it is not playing (or has played).
    @State private var lightUp: LightUp?
    /// True while the first poster's art is printed ahead of the light coming up.
    @State private var warming = false
    @State private var lastLayout: TodayLayout?
    /// Painting the other pages, and the light to come, behind what is on screen.
    @State private var paintingAhead: Task<Void, Never>?
    /// Where Directions and the needs start, from the top of the screen: each page's plan
    /// sits just above it.
    @State private var controlsTop: CGFloat = 0
    @Environment(\.displayScale) private var displayScale
    @Namespace private var zoom

    private struct LightUp: Equatable {
        /// 0 before, 1 arrived: the name, the plan and Sally.
        var arrival: CGFloat
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { proxy in
                let layout = TodayLayout(
                    size: CGSize(width: proxy.size.width,
                                 height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom),
                    top: proxy.safeAreaInsets.top,
                    isPlanning: planningTown != nil
                )
                content(layout)
                    .onChange(of: layout, initial: true) { lastLayout = layout }
            }
            .background(Color.keyInk)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbarColorScheme(currentLight?.isDark == false ? .light : .dark, for: .navigationBar)
            .statusBarInk(on: currentLight?.isDark == false ? .light : .dark)
            .navigationDestination(for: TodayRoute.self) { destination($0) }
        }
        .sheet(isPresented: $settingsShown) { SettingsView() }
        .sheet(isPresented: $townsShown) { TownPicker() }
        .task { await tick() }
        .task { openLaunchScreen() }
        .onChange(of: model.origin) { refresh() }
        .onChange(of: model.dataState) { refresh() }
        .onChange(of: store.revision) { refresh() }
        .onChange(of: TripLog.shared.visitedPlaceIDs) { refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = AppClock.now; refresh() }
        }
        .onChange(of: planner.ideas) { _, ideas in ideasChanged(ideas) }
        .onChange(of: lastLayout) { paintAhead(planner.ideas) }
        .onChange(of: model.tabRequest) {
            settingsShown = false
            townsShown = false
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ layout: TodayLayout) -> some View {
        let ideas = planner.ideas
        if model.origin == nil {
            NoOriginPoster(layout: layout, chooseTown: { townsShown = true })
        } else if ideas.isEmpty || warming {
            QuietPoster(
                layout: layout, origin: model.origin, now: now, isReady: planner.isReady && model.dataState == .ready && !warming,
                lightOverride: warming ? ideas.first.map { earlierLight(light(for: $0)) } : nil,
                openNeed: { path.append(.category(PlaceCategory($0))) }
            )
        } else {
            ZStack(alignment: .bottom) {
                pager(ideas, layout: layout)
                    .ignoresSafeArea()
                plan(ideas, layout: layout)
            }
        }
    }

    private func pager(_ ideas: [DayIdea], layout: TodayLayout) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(Array(ideas.enumerated()), id: \.element.id) { index, idea in
                    let isFirst = index == 0
                    IdeaPoster(
                        subject: PosterSubject(id: idea.hero.id, name: idea.posterTitle, coordinate: idea.hero.coordinate),
                        title: Self.posterName(idea.posterTitle),
                        line: line(for: idea),
                        light: light(for: idea),
                        layout: layout,
                        floor: layout.floor(rows: IdeaPlan.steps(for: idea).count),
                        pageCount: ideas.count,
                        index: index,
                        rises: isFirst && lightUp != nil,
                        van: isFirst ? Double(lightUp?.arrival ?? 1) : nil,
                        arrival: isFirst ? (lightUp?.arrival ?? 1) : 1
                    )
                    .overlay(alignment: .top) {
                        pagePlan(idea, isCurrent: index == currentIndex(in: ideas), arrival: isFirst ? (lightUp?.arrival ?? 1) : 1)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        // The art runs under the status bar and the tab bar untouched: no soft edge over it.
        .scrollEdgeEffectHidden(true, for: .all)
    }

    /// An idea's plan (what to do, where to sleep), printed on its own page so it travels with
    /// the art when the posters are swiped. Its foot sits just above Directions.
    private func pagePlan(_ idea: DayIdea, isCurrent: Bool, arrival: CGFloat) -> some View {
        IdeaPlan(idea: idea) { open($0) }
            .padding(.horizontal, Space.screen)
            .artTypeLimit()
            .frame(maxWidth: .infinity)
            .frame(height: max(0, controlsTop - Space.sm), alignment: .bottom)
            .opacity(controlsTop > 0 ? arrival : 0)
            .offset(y: (1 - arrival) * 40)
            .accessibilityHidden(!isCurrent)
    }

    /// Directions, settings and the needs, over the foot of the art. They stay put while the
    /// posters, and the plan printed on each, swipe past beneath.
    private func plan(_ ideas: [DayIdea], layout: TodayLayout) -> some View {
        let index = currentIndex(in: ideas)
        let idea = ideas[index]
        let stock = stock(for: light(for: idea))
        let arrival = lightUp?.arrival ?? 1
        return VStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                GoButton(placeName: idea.hero.name) { go(idea) }
                PowerGlance(face: .init(outlook: power.outlook(now: now), isSetUp: power.isSetUp)) {
                    path.append(.power)
                }
                RoundButton("Settings", systemImage: "gearshape.fill") { settingsShown = true }
            }
            if let town = planningTown {
                PlanningLine(town: town, stock: stock, change: { townsShown = true }, stop: { model.useLiveLocation() })
            }
            NeedsStrip(meters: { model.best(for: $0)?.distanceMeters }) { need in
                path.append(.category(PlaceCategory(need)))
            }
        }
        .animation(reduceMotion ? Motion.crossfade : Motion.change, value: idea.id)
        .padding(.horizontal, Space.screen)
        .padding(.bottom, Space.sm)
        .artTypeLimit()
        .opacity(arrival)
        .offset(y: (1 - arrival) * 40)
        // Measured outside the arrival offset, so the plans above do not ride it twice.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { controlsTop = $0 }
    }

    // MARK: Words

    /// Keeps a dual name's slash with the first name, so a break never starts a line with it:
    /// "Hipapatua /" over "Reid's Farm".
    static func posterName(_ name: String) -> String {
        name.replacingOccurrences(of: " / ", with: "\u{00A0}/ ")
    }

    /// "Short walk, about 40 min away"; "Tonight, 12 min drive"; "Waterfall, about 1 h from
    /// Wānaka" when planning around a town.
    private func line(for idea: DayIdea) -> String {
        let lead = idea.occasion == .today ? idea.kindLabel : idea.occasion.title
        return "\(lead), \(drive(to: idea))"
    }

    private func drive(to idea: DayIdea) -> String {
        guard let origin = model.origin else { return lowercasedFirst(idea.driveText) }
        let meters = Geo.distance(origin, idea.hero.coordinate)
        let away = planningTown.map { "from \($0.name)" } ?? "away"
        if idea.hero.isApproximate { return "roughly \(Format.distance(meters)) \(away)" }
        if meters < 400 { return planningTown == nil ? "right here" : "in \(planningTown?.name ?? "town")" }
        if let id = idea.hero.placeID, let place = model.place(id: id) {
            let time = eta.driveTime(to: PlaceHit(place: place, distanceMeters: meters), from: origin)
            if !time.isApproximate {
                let from = planningTown.map { " from \($0.name)" } ?? ""
                return "\(Format.span(minutes: time.minutes)) drive\(from)"
            }
        }
        let estimate = DriveTime.estimate(from: origin, to: idea.hero.coordinate)
        if let instead = estimate.instead { return "\(Format.distance(meters)) \(away), \(instead)" }
        return "about \(Format.span(minutes: Format.roundedDriveMinutes(estimate.minutes))) \(away)"
    }

    private func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.lowercased() + text.dropFirst()
    }

    private var planningTown: Town? {
        if case .town(let town) = model.originSource { return town }
        return nil
    }

    /// Where the pager is in `ideas`; the first idea until it has scrolled.
    private func currentIndex(in ideas: [DayIdea]) -> Int {
        ideas.firstIndex { $0.id == page } ?? 0
    }

    // MARK: Light

    private func light(for idea: DayIdea) -> LandLight {
        TodayLight.at(idea.hero.coordinate, date: now)
    }

    private var currentLight: LandLight? {
        let ideas = planner.ideas
        guard !ideas.isEmpty else { return model.origin.map { TodayLight.at($0, date: now) } }
        if warming { return earlierLight(light(for: ideas[0])) }
        return light(for: ideas[currentIndex(in: ideas)])
    }

    /// Ink on light art, paper on dark art, so the plan always stands off the land.
    private func stock(for light: LandLight) -> Panel<EmptyView>.Stock {
        light.isDark ? .paper : .ink
    }

    // MARK: Actions

    private func open(_ step: DayIdea.Step) {
        if let id = step.placeID, let place = model.place(id: id) {
            path.append(.place(place))
        } else if let savedID = step.savedID, let item = savedItem(savedID) {
            switch item.source {
            case .place(let place): path.append(.place(place))
            case .pin(let key): path.append(.pin(key))
            }
        }
    }

    private func go(_ idea: DayIdea) {
        if let id = idea.hero.placeID, let place = model.place(id: id) {
            Directions.open(place)
        } else if let savedID = idea.hero.savedID, let item = savedItem(savedID) {
            Directions.open(item)
        }
    }

    private func savedItem(_ id: String) -> SavedItem? {
        model.savedItems(in: store).first { $0.id == id }
    }

    @ViewBuilder
    private func destination(_ route: TodayRoute) -> some View {
        switch route {
        case .place(let place):
            PlaceDestination(place: place)
        case .pin(let key):
            PinDetailView(key: key)
        case .category(let category):
            CategoryListView(category: category, zoom: zoom) { path.append(.place($0)) }
        case .power:
            PowerView(open: { path.append(.place($0)) }, setUp: { path.append(.powerSetup) })
        case .powerSetup:
            PowerSetupView()
        }
    }

    /// `-sallyScreen power` and `-sallyScreen powerSetup` (DEBUG): open on the Power screen.
    private func openLaunchScreen() {
        #if DEBUG
        switch LaunchOptions.current.screen {
        case .power: path = [.power]
        case .powerSetup: path = [.power, .powerSetup]
        default: break
        }
        #endif
    }

    // MARK: Keeping up

    /// Re-judges the ideas once a minute; the planner only works when the quarter hour, the
    /// day or the place has changed.
    private func tick() async {
        refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            now = AppClock.now
            refresh()
            paintAhead(planner.ideas)
        }
    }

    private func refresh() {
        planner.update(model: model, store: store, trip: .shared, origin: model.origin, now: now)
    }

    private func ideasChanged(_ ideas: [DayIdea]) {
        if let pendingPage, !ideas.isEmpty {
            self.pendingPage = nil
            page = ideas[min(max(pendingPage, 0), ideas.count - 1)].id
        } else if !ideas.contains(where: { $0.id == page }) {
            page = ideas.first?.id
        }
        if let origin = model.origin {
            let hits = ideas.compactMap { idea in
                idea.hero.placeID.flatMap(model.place(id:)).map {
                    PlaceHit(place: $0, distanceMeters: Geo.distance(origin, $0.coordinate))
                }
            }
            Task { await eta.refresh(hits, from: origin) }
        }
        startLightUpIfDue(ideas)
        paintAhead(ideas)
    }

    // MARK: Painting ahead

    /// How far ahead the light is painted: a poster changes its light every half hour or so, and
    /// the new one is waiting.
    private static let lightAhead: [TimeInterval] = [20, 40, 60].map { $0 * 60 }

    /// Paints every page in the light now, nearest the page on screen first, then each page in
    /// the light of the next hour (to disk only), all behind anything on screen. Swiping to a
    /// page or the light moving on then shows a finished poster instead of waiting for one.
    private func paintAhead(_ ideas: [DayIdea]) {
        guard let layout = lastLayout, !ideas.isEmpty else { return }
        paintingAhead?.cancel()
        let current = currentIndex(in: ideas)
        let scale = displayScale
        let date = now
        let pages = ideas.indices.sorted { abs($0 - current) < abs($1 - current) }.map { index in
            let idea = ideas[index]
            let floor = layout.floor(rows: IdeaPlan.steps(for: idea).count)
            return (subject: PosterSubject(id: idea.hero.id, name: idea.posterTitle, coordinate: idea.hero.coordinate),
                    floor: floor, hill: floor < 1 || index == 0)
        }
        paintingAhead = Task {
            for page in pages {
                guard !Task.isCancelled else { return }
                await LandSnapshot.prepare(subject: page.subject, light: TodayLight.at(page.subject.coordinate, date: date),
                                           size: layout.size, scale: scale, horizon: layout.horizon,
                                           overscan: LandPoster.overscan, floor: page.floor, hill: page.hill, keep: true)
            }
            for ahead in Self.lightAhead {
                for page in pages {
                    guard !Task.isCancelled else { return }
                    let light = TodayLight.at(page.subject.coordinate, date: date.addingTimeInterval(ahead))
                    await LandSnapshot.prepare(subject: page.subject, light: light, size: layout.size, scale: scale,
                                               horizon: layout.horizon, overscan: LandPoster.overscan,
                                               floor: page.floor, hill: page.hill, keep: false)
                }
            }
        }
    }

    // MARK: The light comes up

    private static let lightUpKey = "today.lightUpDay"

    private func startLightUpIfDue(_ ideas: [DayIdea]) {
        guard !ideas.isEmpty, lightUp == nil, !reduceMotion, currentIndex(in: ideas) == 0 else { return }
        let day = DayPlanner.dayKey(AppClock.now, calendar: .newZealand)
        let replay = LaunchOptions.current.replayLightUp && !LightUpReplay.done
        guard replay || UserDefaults.standard.string(forKey: Self.lightUpKey) != day else { return }
        LightUpReplay.done = true
        UserDefaults.standard.set(day, forKey: Self.lightUpKey)
        lightUp = LightUp(arrival: 0)
        warming = true
        Task {
            // Never hold the morning back for long: on a slow print the light comes up anyway.
            let printing = Task { await warm(ideas.first, layout: lastLayout) }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await printing.value }
                group.addTask { try? await Task.sleep(for: .seconds(2.5)) }
                await group.next()
                group.cancelAll()
            }
            warming = false
            withAnimation(.timingCurve(0.25, 0.1, 0.25, 1, duration: Motion.lightUp)) {
                lightUp?.arrival = 1
            }
            try? await Task.sleep(for: .seconds(Motion.lightUp + 0.6))
            lightUp = nil
        }
    }

    /// The light the poster comes up from, as `LandPoster` paints it.
    private func earlierLight(_ light: LandLight) -> LandLight {
        LandLight(mood: light.earlierMood, sunAzimuth: light.sunAzimuth, sunAltitude: light.sunAltitude - 8, moon: light.moon)
    }

    /// Prints the first poster in the light now and in the light before, as `LandPoster` will
    /// ask for them, so the sun starts climbing the moment the poster appears, with the name
    /// and the plan arriving alongside rather than ahead of it.
    private func warm(_ idea: DayIdea?, layout: TodayLayout?) async {
        guard let idea, let layout else { return }
        let subject = PosterSubject(id: idea.hero.id, name: Self.posterName(idea.posterTitle), coordinate: idea.hero.coordinate)
        let light = light(for: idea)
        let earlier = earlierLight(light)
        async let now = LandSnapshot.art(
            subject: subject, light: light, size: layout.size, scale: displayScale, horizon: layout.horizon,
            overscan: LandPoster.overscan, floor: layout.floor(rows: IdeaPlan.steps(for: idea).count), hill: true
        )
        async let before = LandSnapshot.art(
            subject: subject, light: light, paintedIn: earlier, size: layout.size, scale: displayScale,
            horizon: layout.horizon, overscan: LandPoster.overscan, floor: layout.floor(rows: IdeaPlan.steps(for: idea).count), hill: true
        )
        _ = await (now, before)
    }
}

/// `-sallyLightUp` replays the light once per launch, not on every return to the tab.
private enum LightUpReplay {
    @MainActor static var done = false
}

/// Screens Today pushes.
enum TodayRoute: Hashable {
    case place(Place)
    case pin(String)
    case category(PlaceCategory)
    /// Solar, the batteries and where to top up.
    case power
    case powerSetup
}

/// Planning around a town: whose town it is, a way to change it and a way back to here.
private struct PlanningLine: View {
    let town: Town
    let stock: Panel<EmptyView>.Stock
    let change: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: Space.xs) {
            Button(action: change) {
                Label("Planning around \(town.name)", systemImage: "signpost.right.fill")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(minHeight: HitTarget.minimum)
                    .padding(.leading, Space.md)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Choose another town")
            PanelButton(title: "Use my location", stock: stock, isPrimary: true, isCompact: true, action: stop)
                .fixedSize()
        }
        .padding(Space.xxs)
        .foregroundStyle(stock.text)
        .background(stock.fill, in: .capsule)
    }
}

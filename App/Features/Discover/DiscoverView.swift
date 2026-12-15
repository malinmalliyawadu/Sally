import SallyCore
import SwiftUI

/// The Discover tab: what is worth pulling over for around here.
///
/// Reads top to bottom like the road does: a brown tourist sign with the few best things in
/// reach for the light that is left, his own lists nearby, then the best of each kind with
/// "See all" into a ranked, filterable list. A reach control widens the net; a sparse place
/// widens it by itself and says so.
struct DiscoverView: View {
    /// Switches the root tab, for "See all" on his lists.
    var showTab: (AppTab) -> Void = { _ in }

    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(ETAService.self) private var eta
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reach: DiscoverReach = DiscoverLaunch.reach ?? .around
    @State private var snapshot: DiscoverSnapshot?
    @State private var path: [DiscoverRoute] = []
    @State private var showTownPicker = false
    @State private var introPlayed = false
    @State private var appliedLaunch = false
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $path) {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                let now = AppClock.now
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ScreenTitle("Discover")
                            .padding(.top, Space.xs)
                        ReachChips(reach: $reach)
                            .padding(.horizontal, -Space.screen)
                            .padding(.top, Space.sm)
                            .padding(.bottom, Space.sm)
                        content(now: now)
                    }
                    .padding(.horizontal, Space.screen)
                    .padding(.bottom, Space.xl)
                }
                .scrollIndicators(.hidden)
                .scrollEdgeBacking()
                .task(id: key(now: now)) { await compute(now: now) }
                .task(id: snapshot != nil) { launchScroll(proxy) }
                }
            }
            .background(Color.surface)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: DiscoverRoute.self) { route in
                destination(route)
            }
            .sheet(isPresented: $showTownPicker) { TownPicker() }
            .task(id: model.dataState) { applyLaunch() }
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(now: Date) -> some View {
        if model.dataState == .unavailable {
            Card {
                EmptyState(
                    symbol: "externaldrive.badge.exclamationmark",
                    title: "Places are missing",
                    message: "This build has no place data. Reinstall Sally to restore it."
                )
            }
        } else if model.origin == nil {
            OriginNeededCard(onChooseTown: { showTownPicker = true })
        } else if let snapshot {
            board(snapshot, now: now)
            if snapshot.widened, !snapshot.board.isEmpty {
                Label("Little is listed \(snapshot.requestedReach.phrase), so these reach further.", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.top, Space.sm)
                    .padding(.horizontal, Space.xxs)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !snapshot.lists.isEmpty {
                lists(snapshot).id("lists")
            }
            ForEach(snapshot.sections) { section in
                kindSection(section, snapshot: snapshot, now: now).id(section.kind.rawValue)
            }
            attribution
                .padding(.top, Space.xl)
                .id("footer")
        } else {
            DiscoverBoardPlaceholder()
        }
    }

    private func board(_ snapshot: DiscoverSnapshot, now: Date) -> some View {
        DiscoverBoard(
            snapshot: snapshot, now: now,
            playsIntro: !introPlayed,
            onIntroFinished: { introPlayed = true },
            open: open,
            zoom: zoom
        )
        .id(snapshot.reach)
        .transition(.opacity)
    }

    private func lists(_ snapshot: DiscoverSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(
                "On your lists nearby",
                subtitle: listsSubtitle(snapshot),
                actionTitle: "See all",
                action: { showTab(.saved) }
            )
            DiscoverListsStrip(hits: Array(snapshot.lists.prefix(12))) { item in
                switch item.source {
                case .place(let place): open(place)
                case .pin(let key): path.append(.pin(key))
                }
            }
            .padding(.horizontal, -Space.screen)
        }
        .padding(.top, Space.xl)
    }

    private func listsSubtitle(_ snapshot: DiscoverSnapshot) -> String {
        let count = snapshot.lists.count
        let things = count == 1 ? "1 place" : "\(count) places"
        return "\(things) you saved, \(snapshot.reach.phrase)"
    }

    private func kindSection(_ section: DiscoverSnapshot.Section, snapshot: DiscoverSnapshot, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(
                section.kind.pluralName,
                subtitle: countLine(section, reach: snapshot.reach),
                actionTitle: "See all",
                action: { path.append(.kind(section.kind, snapshot.reach)) }
            )
            Card {
                ForEach(Array(section.picks.enumerated()), id: \.element.id) { index, pick in
                    if index > 0 { CardDivider() }
                    DiscoverRow(
                        hit: pick.hit, listNote: pick.listNote,
                        aside: DiscoverPicker.fitsLight(pick.hit, window: snapshot.window) ? nil : lightAside(pick.place, window: snapshot.window)
                    ) { open(pick.place) }
                    .matchedTransitionSource(id: pick.id, in: zoom)
                }
            }
        }
        .padding(.top, Space.xl)
    }

    private func countLine(_ section: DiscoverSnapshot.Section, reach: DiscoverReach) -> String {
        let total = section.total >= DiscoverSnapshot.countCap ? "\(DiscoverSnapshot.countCap)+" : "\(section.total)"
        return "\(total) \(reach.phrase)"
    }

    /// Said beside a walk that the light will not allow, so the order is explained.
    private func lightAside(_ place: Place, window: DaylightWindow) -> String? {
        if place.isOvernightWalk { return nil }
        return window.phase == .night ? "a full day" : "too long for today's light"
    }

    private var attribution: some View {
        Text("Walks from the Department of Conservation (CC BY 4.0). Sights, lookouts, beaches and pools from OpenStreetMap contributors (ODbL).")
            .font(.footnote)
            .foregroundStyle(Color.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.xxs)
    }

    // MARK: Navigation

    @ViewBuilder
    private func destination(_ route: DiscoverRoute) -> some View {
        switch route {
        case .place(let place):
            PlaceDestination(place: place)
                .navigationTransition(.zoom(sourceID: place.id, in: zoom))
        case .pin(let key):
            PinDetailView(key: key)
        case .kind(let kind, let reach):
            DiscoverListView(kind: kind, initialReach: reach, zoom: zoom, open: open)
        }
    }

    private func open(_ place: Place) {
        path.append(.place(place))
    }

    // MARK: Computing

    private func key(now: Date) -> DiscoverSnapshot.Key? {
        guard model.dataState == .ready, let origin = model.origin else { return nil }
        return DiscoverSnapshot.Key(origin: origin, reach: reach, now: now, savedRevision: store.revision)
    }

    private func compute(now: Date) async {
        guard let key = key(now: now), let origin = model.origin else { return }
        if snapshot?.key == key { return }
        let saved = model.savedNearest(in: store, within: DiscoverReach.further.radiusMeters)
            .filter { $0.item.place == nil || $0.item.place?.kind.isDiscovery == true }
        let result = await DiscoverSnapshot.make(
            key: key, catalog: model.catalog, origin: origin, reach: reach, now: now, saved: saved
        )
        guard !Task.isCancelled else { return }
        withAnimation(snapshot == nil ? nil : Motion.adaptive(Motion.change, reduceMotion: reduceMotion)) {
            snapshot = result
        }
        await eta.refresh(result.board.map(\.hit), from: origin)
    }

    // MARK: Launch options

    /// `-sallyScrollTo <lists|walk|hotPool|...|footer>` on the Discover tab, for screenshots.
    private func launchScroll(_ proxy: ScrollViewProxy) {
        #if DEBUG
        guard snapshot != nil, DiscoverLaunch.current.placeID == nil, DiscoverLaunch.current.kind == nil,
              let anchor = LaunchOptions.current.scrollTo else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            proxy.scrollTo(anchor, anchor: .top)
        }
        #endif
    }

    private func applyLaunch() {
        guard !appliedLaunch, model.dataState == .ready else { return }
        appliedLaunch = true
        #if DEBUG
        let launch = DiscoverLaunch.current
        if launch.seedPins { DiscoverDebugSeed.pins(in: store) }
        if let id = launch.placeID, let place = model.place(id: id) {
            introPlayed = true
            path = [.place(place)]
        } else if let kind = launch.kind {
            introPlayed = true
            path = [.kind(kind, reach)]
        }
        #endif
    }
}

/// Where Discover's stack can go.
enum DiscoverRoute: Hashable {
    case place(Place)
    case pin(String)
    case kind(PlaceKind, DiscoverReach)
}

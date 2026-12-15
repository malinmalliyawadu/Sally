import SallyCore
import SwiftUI

/// The dashboard: where Sally is, the sign board with the nearest usable answer for each
/// essential, tonight's daylight and weather, then the next few options and top-ups.
struct NowView: View {
    @Environment(AppModel.self) private var model
    @Environment(Connectivity.self) private var connectivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [NowRoute] = []
    @State private var showTownPicker = false
    @State private var showSettings = false
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $path) {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                let now = AppClock.now
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        NowHeader(onChangeOrigin: { showTownPicker = true }, onSettings: { showSettings = true })
                            .padding(.bottom, Space.md)
                        content(now: now)
                    }
                    .padding(.horizontal, Space.screen)
                    .padding(.bottom, Space.xl)
                }
                .scrollIndicators(.hidden)
                .scrollEdgeBacking()
            }
            .background(Color.surface)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: NowRoute.self) { route in
                switch route {
                case .place(let place):
                    PlaceDestination(place: place)
                        .navigationTransition(.zoom(sourceID: place.id, in: zoom))
                case .category(let category):
                    CategoryListView(category: category, zoom: zoom, open: open)
                }
            }
            .task(id: model.dataState) { applyLaunchRoute() }
            .sheet(isPresented: $showTownPicker) {
                TownPicker()
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .onChange(of: model.tabRequest) {
                // Another tab was asked for, for example "See them" after an import from
                // Settings: put the sheets away so that tab shows.
                showSettings = false
                showTownPicker = false
            }
        }
    }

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
        } else {
            board(now: now)
            if isRemote {
                Label("Remote area. These are the nearest anywhere.", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.top, Space.sm)
                    .padding(.horizontal, Space.xxs)
            }
            if !connectivity.isOnline {
                Label("Offline. Distances, hours and sunset still work; drive times are estimates.", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.top, Space.sm)
                    .padding(.horizontal, Space.xxs)
                    .transition(.opacity)
            }
            TonightCard(now: now)
                .padding(.top, Space.lg)
            NowSections(
                now: now, open: open,
                showCategory: { path.append(.category($0)) },
                showSaved: { model.show(.saved) },
                zoom: zoom
            )
        }
    }

    private func board(now: Date) -> some View {
        let items = Essential.allCases.map { BoardItem(essential: $0, hit: model.best(for: $0)) }
        return SignBoard(
            items: model.hasAnswers ? items : [],
            playsIntro: !model.introPlayed,
            onIntroFinished: { model.introPlayed = true }
        ) { item in
            if let hit = item.hit {
                SignBoardRow(
                    symbol: item.essential.symbolName,
                    label: item.essential.title,
                    name: hit.place.name,
                    meters: hit.distanceMeters,
                    onOpen: { open(hit.place) },
                    onGo: { Directions.open(hit.place) }
                ) {
                    BoardDetailLine(essential: item.essential, hit: hit, now: now)
                }
                .matchedTransitionSource(id: hit.place.id, in: zoom)
            } else {
                SignBoardRow(
                    symbol: item.essential.symbolName, label: item.essential.title, name: Essential.nothingNearby, meters: nil,
                    onOpen: { path.append(.category(PlaceCategory(item.essential))) }
                )
            }
        }
        // Full width even while empty, so the placeholder never lays out in a sliver as
        // the answers arrive.
        .frame(maxWidth: .infinity, minHeight: model.hasAnswers ? 0 : 360, alignment: .top)
        .overlay {
            if !model.hasAnswers { BoardPlaceholder() }
        }
        .animation(Motion.adaptive(Motion.enter, reduceMotion: reduceMotion), value: model.hasAnswers)
    }

    /// True when every essential's best answer is more than 50 km away.
    private var isRemote: Bool {
        let bests = Essential.allCases.compactMap { model.best(for: $0)?.distanceMeters }
        return !bests.isEmpty && bests.allSatisfy { $0 > 50_000 }
    }

    private func open(_ place: Place) {
        path.append(.place(place))
    }

    /// `-sallyPlace` and `-sallyScreen` (DEBUG launch arguments), once the data is in.
    @State private var appliedLaunchRoute = false

    private func applyLaunchRoute() {
        guard !appliedLaunchRoute, model.dataState == .ready else { return }
        appliedLaunchRoute = true
        let options = LaunchOptions.current
        if let id = options.placeID, let place = model.place(id: id) {
            model.introPlayed = true
            path = [.place(place)]
        }
        switch options.screen {
        case .settings: showSettings = true
        case .towns: showTownPicker = true
        case nil: break
        }
    }
}

/// Where the Now tab's stack can go.
enum NowRoute: Hashable {
    case place(Place)
    case category(PlaceCategory)
}

private struct BoardItem: Identifiable {
    let essential: Essential
    let hit: PlaceHit?
    var id: String { essential.rawValue }
}

/// The one secondary line under a board destination: drive time, then the single most
/// useful qualifier for that essential.
///
/// - Shower and Food: open status (SallyCore's `Format.status` wording, plate when it matters).
/// - Sleep: cost and type ("Free", "DOC, $15", "Holiday park"), plus a members-only or
///   self-contained-only plate when one applies.
/// - Diesel: the brand tier ("Discount brand"), and the last price Malin logged there with
///   its age. Never anything that reads as a live price.
///
/// One line when it fits; otherwise the parts wrap onto a second line, left aligned.
private struct BoardDetailLine: View {
    let essential: Essential
    let hit: PlaceHit
    let now: Date

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(UserStore.self) private var store

    var body: some View {
        // Wraps part by part, so a third fact moves to a second line instead of stacking
        // all three and breaking the board's row rhythm.
        FlowLayout(spacing: Space.sm, lineSpacing: Space.xxs) { parts }
            .padding(.top, 1)
    }

    @ViewBuilder
    private var parts: some View {
        Label(eta.driveTime(to: hit, from: model.origin).label, systemImage: "car.fill")
            .labelStyle(BoardLabelStyle())
        let place = hit.place
        switch essential {
        case .shower, .food:
            let kind = StatusPlate.kind(for: place.usableStatus(at: now), now: now)
            if kind != .unknown { StatusPlate(kind, context: .sign) }
        case .sleep:
            if let camp = place.camp {
                Label(camp.shortCostAndType, systemImage: camp.fee == .free ? "checkmark.circle" : "dollarsign.circle")
                    .labelStyle(BoardLabelStyle())
            }
            if place.isMembersOnly {
                StatusPlate(.membersOnly, context: .sign)
            } else if place.isSelfContainedOnly {
                StatusPlate(.selfContainedOnly, context: .sign)
            }
        case .diesel:
            if let tier = place.fuel?.tier {
                Label(tier.displayName, systemImage: "tag")
                    .labelStyle(BoardLabelStyle())
            }
            if let caution = StatusPlate.Kind.caution(for: place) {
                StatusPlate(caution, context: .sign)
            }
            if let log = store.latestDieselPrice(at: place.id) {
                Label(DieselFormat.logged(log.centsPerLitre, at: log.loggedAt, now: now), systemImage: "pencil")
                .labelStyle(BoardLabelStyle())
            }
        }
    }
}

private struct BoardLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.caption.weight(.bold)).imageScale(.small)
            configuration.title.font(.footnote.weight(.semibold))
        }
        .foregroundStyle(Color.signGreenLegendSecondary)
        .lineLimit(1)
    }
}

/// Shown in the board's place while answers are first worked out: a still, quiet board.
private struct BoardPlaceholder: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.board, style: .continuous)
        VStack(spacing: Space.sm) {
            Image(systemName: "signpost.right.fill")
                .font(.system(size: 30, weight: .semibold))
            Text("Reading the signs")
                .signFont(.legend)
        }
        .foregroundStyle(Color.signGreenLegendSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.signGreen, in: shape)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.concentric(Radius.board, inset: Radius.keylineInset), style: .continuous)
                .strokeBorder(Color.signWhite, lineWidth: Radius.keylineWidth)
                .padding(Radius.keylineInset)
        }
        .accessibilityElement(children: .combine)
    }
}

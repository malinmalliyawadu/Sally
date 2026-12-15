import SallyCore
import SwiftUI

/// The ranked list for one of the eight categories, pushed from the Search browse grid or
/// from Now. Rows zoom into the detail screen through the pushing stack's `zoom` namespace.
///
/// The header says how the list is ordered, in plain words, and where from. Sleep and Diesel
/// can switch between Sally's order and strictly nearest; categories where it helps have
/// filter chips. Every row in a category has the same anatomy: name, one category line,
/// status, and distance with drive time beneath it on the right. Closed places stay listed,
/// quieter, with their plate. Ranking runs off the main thread; rows are lazy.
struct CategoryListView: View {
    let category: PlaceCategory
    let zoom: Namespace.ID
    let open: (Place) -> Void

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(UserStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter = LaunchOptions.current.listFilter.flatMap(ListFilter.init(rawValue:)) ?? .all
    @State private var order = LaunchOptions.current.listOrder.flatMap(ListOrder.init(rawValue:)) ?? .sally
    @State private var hits: [PlaceHit]?
    @State private var tick = 0
    @State private var showDieselLog = LaunchOptions.current.dieselLog

    var body: some View {
        let now = AppClock.now
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                header
                if !category.filters.isEmpty { chips }
                if category == .diesel { DieselLogLink { showDieselLog = true } }
                list(now: now)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .background(Color.surface)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showDieselLog) { DieselLogView() }
        .task(id: rankKey) { await rank() }
        .task {
            // Open-now status moves with the clock; re-rank once a minute.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                tick += 1
            }
        }
    }

    // MARK: Header

    private var header: some View {
        ScreenTitle(category.title) { orderLine }
    }

    @ViewBuilder
    private var orderLine: some View {
        let text = category.orderDescription(order, profile: model.profile)
        let label = HStack(spacing: 5) {
            Image(systemName: "arrow.up.arrow.down")
                .imageScale(.small)
            Text(text)
                .contentTransition(.opacity)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.ink)

        if category.offersOrderChoice(profile: model.profile) {
            Menu {
                Picker("Order", selection: orderBinding) {
                    Text(category.orderDescription(.sally, profile: model.profile)).tag(ListOrder.sally)
                    Text("Nearest first").tag(ListOrder.nearest)
                }
            } label: {
                HStack(spacing: 5) {
                    label
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.inkSecondary)
                }
                .frame(minHeight: HitTarget.minimum)
                .contentShape(.rect)
            }
            .accessibilityLabel("Order: \(text)")
            .accessibilityHint("Changes how the list is ordered")
            .padding(.vertical, -10)
        } else {
            label
                .accessibilityLabel("Order: \(text)")
        }
    }

    private var chips: some View {
        ChipRow(clipsToBounds: false) {
            ForEach(category.filters) { option in
                Chip(option.title, systemImage: option.symbol, isSelected: filter == option) {
                    filter = option
                }
            }
        }
    }

    private var orderBinding: Binding<ListOrder> {
        Binding(get: { order }, set: { newValue in
            Haptics.select()
            order = newValue
        })
    }

    // MARK: List

    @ViewBuilder
    private func list(now: Date) -> some View {
        if let hits {
            if hits.isEmpty {
                Card { emptyState }
                    .transition(.opacity)
            } else {
                let prices = category == .diesel ? store.latestDieselPrices(at: Set(hits.map(\.id))) : [:]
                Card {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                            CategoryRow(
                                hit: hit, category: category, now: now,
                                drive: eta.driveTime(to: hit, from: model.origin),
                                price: prices[hit.id]
                            ) { open(hit.place) }
                            .overlay(alignment: .top) {
                                if index > 0 { CardDivider() }
                            }
                            .matchedTransitionSource(id: hit.place.id, in: zoom)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.origin == nil {
            EmptyState(symbol: "location.slash", title: "Where are you?", message: "Turn on location, or plan around a town from Now.")
        } else if filter == .all {
            EmptyState(symbol: "signpost.right", title: Essential.nothingNearby, message: category.emptyMessage)
        } else {
            EmptyState(
                symbol: "line.3.horizontal.decrease",
                title: emptyTitle,
                message: emptyMessage,
                actionTitle: "Show all",
                action: { filter = .all }
            )
        }
    }

    private var emptyTitle: String {
        switch filter {
        case .openNow: "Nothing known to be open"
        case .nzmca where !model.profile.nzmcaMember: "NZMCA parks are for members"
        default: "No \(filter.title.lowercased()) \(category == .sleep ? "camps" : "stations") nearby"
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .openNow:
            category == .diesel
                ? "Most stations do not list their hours, so they are left out here. Show all to see every station."
                : "Places with no hours listed are left out here. Show all to see everything nearby."
        case .nzmca where !model.profile.nzmcaMember:
            "Turn on NZMCA in Settings, under Memberships, to see them."
        case .free, .doc, .holidayParks, .nzmca:
            model.profile.selfContained ? "None within reach of here." : "None within reach. Camps for self-contained vans are hidden until you mark Sally certified in Settings."
        default:
            "None within reach of here."
        }
    }

    // MARK: Ranking

    private struct RankKey: Equatable {
        let category: PlaceCategory
        let filter: ListFilter
        let order: ListOrder
        let profile: TravelProfile
        let origin: Coordinate?
        let data: AppModel.DataState
        let tick: Int
    }

    private var rankKey: RankKey {
        RankKey(category: category, filter: filter, order: order, profile: model.profile, origin: model.origin, data: model.dataState, tick: tick)
    }

    private func rank() async {
        guard model.dataState == .ready, let origin = model.origin else {
            if hits == nil, model.dataState == .ready { hits = [] }
            return
        }
        let result = await CategoryListing.rank(
            catalog: model.catalog, category: category, filter: filter, order: order,
            profile: model.profile, origin: origin, now: AppClock.now
        )
        guard !Task.isCancelled else { return }
        if hits == nil || hits?.map(\.id) == result.map(\.id) {
            hits = result
        } else {
            withAnimation(Motion.adaptive(Motion.change, reduceMotion: reduceMotion)) { hits = result }
        }
        await eta.refresh(Array(result.prefix(ETAService.batchSize)), from: origin)
    }
}

// MARK: - Row

/// A category list row. Same anatomy for every place in a category:
///
/// - Sleep: type and cost ("Freedom camping, free", "DOC campsite, $15"), plus members-only
///   or self-contained-only plates.
/// - Diesel: brand tier, and the price Malin logged there with its age.
/// - Shower: the chain, and the member-access status.
/// - Food and top-ups: open status.
///
/// Distance sits on the right with drive time under it. A closed place is quieter but keeps
/// its red plate.
private struct CategoryRow: View {
    let hit: PlaceHit
    let category: PlaceCategory
    let now: Date
    let drive: DriveTime
    let price: DieselPriceSnapshot?
    let action: () -> Void

    var body: some View {
        let status = hit.place.usableStatus(at: now)
        let kind = StatusPlate.kind(for: status, now: now)
        let isClosed = status.isOpen == false
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.sm) {
                PlaceTile(place: hit.place)
                    .opacity(isClosed ? 0.45 : 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.place.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isClosed ? Color.inkSecondary : Color.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let line = categoryLine {
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(Color.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let price {
                        Label(DieselFormat.logged(price.centsPerLitre, at: price.loggedAt, now: now), systemImage: "pencil")
                            .labelStyle(TightLabelStyle())
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.ink)
                    }
                    plates(kind: kind)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    DistanceLegend(meters: hit.distanceMeters, style: .row)
                        .opacity(isClosed ? 0.6 : 1)
                    Text(drive.label)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Color.inkSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minHeight: HitTarget.minimum)
            .contentShape(.rect)
        }
        .buttonStyle(PlaceRowStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows details")
    }

    /// The one line that says what this place is, in the same shape for every row.
    private var categoryLine: String? {
        let place = hit.place
        switch category {
        case .sleep:
            guard let camp = place.camp else { return "Campsite, fee unknown" }
            return "\(camp.displayName), \(camp.costWord)"
        case .diesel:
            guard let fuel = place.fuel else { return nil }
            let tier = fuel.tier.displayName
            if let brand = place.brand, !place.name.localizedCaseInsensitiveContains(brand) {
                return "\(brand), \(tier.lowercased())"
            }
            return fuel.diesel == nil ? "\(tier), diesel not listed" : tier
        case .shower:
            guard let gym = place.gym else { return nil }
            return gym.isSimplicity == true ? "\(gym.chain.displayName) Simplicity" : gym.chain.displayName
        case .food:
            // SallyCore's words: the brand, else what kind of shop, else its range; then
            // the locality. Parts the name already says are left out.
            return place.quietSubtitle()
        case .toilet, .showers, .water, .dump:
            // A source note such as "Customers only." is what decides whether to go.
            return place.note
        }
    }

    @ViewBuilder
    private func plates(kind: StatusPlate.Kind) -> some View {
        let showsHours = category != .sleep
        let access: StatusPlate.Kind? = hit.place.camp?.type == .nzmca ? .membersOnly
            : hit.place.isSelfContainedOnly ? .selfContainedOnly : StatusPlate.Kind.caution(for: hit.place)
        if (showsHours && (kind != .unknown || category.listsUnknownHours)) || access != nil {
            HStack(spacing: Space.xs) {
                if showsHours, kind != .unknown || category.listsUnknownHours { StatusPlate(kind) }
                if let access { StatusPlate(access) }
            }
            .padding(.top, 2)
        }
    }
}

private extension PlaceCategory {
    /// Lists where "Hours unknown" is worth saying on every row, because opening hours are
    /// the point: food and gyms. Elsewhere a missing status just stays quiet.
    var listsUnknownHours: Bool {
        self == .food || self == .shower
    }
}

/// The way into the diesel log from the Diesel list.
private struct DieselLogLink: View {
    let action: () -> Void

    @Environment(UserStore.self) private var store

    var body: some View {
        let fillUps = store.fillUps()
        let stats = FillUpStats(fillUps.map(FillUpSnapshot.init))
        Button(action: action) {
            LinkCard(symbol: "list.bullet.clipboard", title: "Diesel log", detail: summary(stats))
        }
        .buttonStyle(.pressable)
    }

    private func summary(_ stats: FillUpStats) -> String {
        guard stats.count > 0, let average = stats.averageCentsPerLitre else { return "Your fill-ups, what you paid and economy" }
        var text = "\(stats.count) \(stats.count == 1 ? "fill-up" : "fill-ups"), average \(DieselFormat.price(average))"
        if let economy = stats.litresPer100Km { text += ", \(DieselFormat.economy(economy))" }
        return text
    }
}

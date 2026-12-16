import SallyCore
import SwiftUI

/// The ranked list for one of the eight categories, pushed in Search. Rows zoom into the
/// detail screen through the pushing stack's `zoom` namespace.
///
/// The best answer leads on an ink panel: its photo when Sally has one, its name in big
/// lettering, how far, whether it is usable now, why it is first, and Directions. The rest
/// follow as rows with the same anatomy: name, one category line, status, and distance with
/// drive time beneath it on the right. Closed places stay listed, quieter, with their plate.
///
/// The header says how the list is ordered, in plain words, and where from. Sleep and Diesel
/// can switch between Sally's order and strictly nearest; categories where it helps have
/// filter chips. Ranking runs off the main thread; rows are lazy.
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
                list(now: now)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .softScrollEdges()
        .background(Color.ground)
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
        .foregroundStyle(Color.textPrimary)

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
                        .foregroundStyle(Color.textSecondary)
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
            if let lead = hits.first {
                let prices = category == .diesel ? store.latestDieselPrices(at: Set(hits.map(\.id))) : [:]
                CategoryLead(
                    hit: lead, category: category, now: now,
                    drive: eta.driveTime(to: lead, from: model.origin),
                    price: prices[lead.id],
                    reason: CategoryFacts.reason(lead: lead, in: hits, category: category, order: effectiveOrder),
                    open: { open(lead.place) }
                )
                .matchedTransitionSource(id: lead.place.id, in: zoom)
                .transition(.opacity)
                .id(lead.id)
                if category == .diesel { DieselLogLink { showDieselLog = true } }
                if hits.count > 1 {
                    Card {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(hits.dropFirst().enumerated()), id: \.element.id) { index, hit in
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
            } else {
                Card { emptyState }
                    .transition(.opacity)
            }
        }
    }

    /// The order actually in force: Sally's order only where it differs from nearest.
    private var effectiveOrder: ListOrder {
        category.offersOrderChoice(profile: model.profile) ? order : .nearest
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.origin == nil {
            EmptyState(symbol: "location.slash", title: "Where are you?", message: "Turn on location, or search for a town to plan around.")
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

// MARK: - Lead

/// The best answer, big: its photo when Sally has one, the name in poster lettering, how far
/// and how long a drive, what it is, whether it is usable now, why it leads, and Directions.
private struct CategoryLead: View {
    let hit: PlaceHit
    let category: PlaceCategory
    let now: Date
    let drive: DriveTime
    let price: DieselPriceSnapshot?
    let reason: String?
    let open: () -> Void

    var body: some View {
        let photo = PhotoCatalog.shared.photo(for: hit.place.id).map { PhotoSubject(place: hit.place, bundled: $0) }
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    if let photo {
                        PhotoImage(subject: photo)
                            .frame(height: 188)
                            .frame(maxWidth: .infinity)
                    }
                    facts
                        .padding([.horizontal, .top], Space.md)
                        .padding(.bottom, Space.sm)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows details")

            GoButton(placeName: hit.place.name) { Directions.open(hit.place) }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.xxs)
                .padding(.bottom, photo == nil ? Space.md : Space.xxs)
            if let photo {
                PhotoCredit(subject: photo, color: .paperDim)
                    .padding(.horizontal, Space.md)
                    .padding(.bottom, Space.xxs)
            }
        }
        .foregroundStyle(Color.paper)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.keyInk)
        .clipShape(.rect(cornerRadius: Radius.panel, style: .continuous))
        .prefetchesPhoto(of: hit.place)
    }

    private var facts: some View {
        let status = hit.place.usableStatus(at: now)
        let kind = StatusPlate.kind(for: status, now: now)
        let plates = CategoryFacts.plates(for: hit.place, category: category, status: kind)
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text(hit.place.name)
                .lettering(.title)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                DistanceLegend(meters: hit.distanceMeters)
                Text(drive.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.paperDim)
            }
            if let line = CategoryFacts.line(for: hit.place, category: category) {
                Text(line)
                    .font(.body)
                    .foregroundStyle(Color.paperDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let price {
                Label(DieselFormat.logged(price.centsPerLitre, at: price.loggedAt, now: now), systemImage: "pencil")
                    .labelStyle(TightLabelStyle())
                    .font(.subheadline.weight(.semibold))
            }
            if !plates.isEmpty {
                HStack(spacing: Space.xs) {
                    ForEach(plates, id: \.self) { StatusPlate($0, context: .ink) }
                }
            }
            if let advisory = hit.place.campAdvisory {
                CautionLine(text: advisory, color: .paper)
            }
            if let reason {
                Label(reason, systemImage: "arrow.up.circle.fill")
                    .labelStyle(TightLabelStyle())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.sunlight)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Row

/// A category list row. Same anatomy for every place in a category:
///
/// - Sleep: type and cost ("Freedom camping, free", "DOC campsite, $15"), plus members-only
///   or self-contained-only plates, and "Check the signs on site" where the law is the
///   council's.
/// - Diesel: brand tier, and the price Malin logged there with its age.
/// - Shower: the chain, and the member-access status.
/// - Food and top-ups: open status.
///
/// Distance sits on the right with drive time under it. A closed place is quieter but keeps
/// its plate.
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
        let plates = CategoryFacts.plates(for: hit.place, category: category, status: kind)
        let isClosed = status.isOpen == false
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.sm) {
                PlaceTile(place: hit.place)
                    .opacity(isClosed ? 0.45 : 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.place.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isClosed ? Color.textSecondary : Color.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let line = CategoryFacts.line(for: hit.place, category: category) {
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let price {
                        Label(DieselFormat.logged(price.centsPerLitre, at: price.loggedAt, now: now), systemImage: "pencil")
                            .labelStyle(TightLabelStyle())
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                    }
                    if !plates.isEmpty {
                        HStack(spacing: Space.xs) {
                            ForEach(plates, id: \.self) { StatusPlate($0) }
                        }
                        .padding(.top, 2)
                    }
                    if let advisory = hit.place.campAdvisory {
                        CautionLine(text: advisory, color: .textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    DistanceLegend(meters: hit.distanceMeters, style: .row)
                        .opacity(isClosed ? 0.6 : 1)
                    Text(drive.label)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Color.textSecondary)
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
}

/// "Check the signs on site": the law on freedom camping is the council's, so Sally never
/// says a site is allowed. A warning glyph and the words.
private struct CautionLine: View {
    let text: String
    let color: Color

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .labelStyle(TightLabelStyle())
            .font(.footnote.weight(.semibold))
            .foregroundStyle(color)
    }
}

/// What a list says about a place, shared by the lead and the rows.
private enum CategoryFacts {
    /// The one line that says what this place is, in the same shape for every row.
    static func line(for place: Place, category: PlaceCategory) -> String? {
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
            if gym.isSimplicity == true { return "\(gym.chain.displayName) Simplicity" }
            // "Snap Fitness Wānaka" already says which chain.
            return place.name.localizedCaseInsensitiveContains(gym.chain.displayName) ? nil : gym.chain.displayName
        case .food:
            // SallyCore's words: the brand, else what kind of shop, else its range; then
            // the locality. Parts the name already says are left out.
            return place.quietSubtitle()
        case .toilet, .showers, .water, .dump:
            // A source note such as "Customers only." is what decides whether to go.
            return place.note
        }
    }

    /// Hours where they matter for the list, then members-only, self-contained-only or a
    /// caution from the data.
    static func plates(for place: Place, category: PlaceCategory, status: StatusPlate.Kind) -> [StatusPlate.Kind] {
        var plates: [StatusPlate.Kind] = []
        if category != .sleep, status != .unknown || category.listsUnknownHours { plates.append(status) }
        if place.camp?.type == .nzmca {
            plates.append(.membersOnly)
        } else if place.isSelfContainedOnly {
            plates.append(.selfContainedOnly)
        } else if let caution = StatusPlate.Kind.caution(for: place) {
            plates.append(caution)
        }
        return plates
    }

    /// Why the lead is first, in plain words and only when the data says so: it is the
    /// nearest, or it won on what the order weighs (free, a discount brand, a full
    /// supermarket, a proper campground), or, when a paid camp leads the free-first order,
    /// that it is closer than the nearest free camp in the list.
    static func reason(lead: PlaceHit, in hits: [PlaceHit], category: PlaceCategory, order: ListOrder) -> String? {
        let nearest = hits.map(\.distanceMeters).min() ?? lead.distanceMeters
        let isNearest = lead.distanceMeters <= nearest
        let place = lead.place
        switch category {
        case .sleep where order == .sally && place.camp?.fee == .free:
            return isNearest ? "Free, and the nearest camp" : "Free, so ahead of nearer paid camps"
        case .sleep where order == .sally:
            // A paid or unknown-fee camp leads the free-first order: say why, from the list.
            // Only a free camp further down it proves "closer"; with none listed, say nothing
            // beyond "The nearest", since a filter or the list's length may have hidden one.
            guard let free = hits.filter({ $0.place.camp?.fee == .free }).min(by: { $0.distanceMeters < $1.distanceMeters }),
                  free.distanceMeters > lead.distanceMeters
            else { return isNearest ? "The nearest" : nil }
            return "Closer than the nearest free camp, \(Format.distance(free.distanceMeters)) away"
        case .sleep where order == .nearest && !isNearest && place.camp?.isMarginal != true:
            return "A proper campground, ahead of nearer car parks and motels"
        case .diesel where order == .sally && place.fuel?.tier == .discount:
            return isNearest ? "Discount brand, and the nearest" : "Discount brand, so ahead of nearer stations"
        case .food where !isNearest && place.supermarket?.tier == .fullRange:
            return "Full supermarket, ahead of smaller shops nearer"
        default:
            return isNearest ? "The nearest" : nil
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

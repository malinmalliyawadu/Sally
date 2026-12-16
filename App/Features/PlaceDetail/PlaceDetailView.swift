import SallyCore
import SwiftUI

/// The detail for any place in the dataset, from every tab: a camp, a gym, a waterfall, a
/// diesel station. One anatomy (`DetailScaffold`), filled with what the data knows:
///
/// 1. The art: the place's photo, or its own poster in the light right now.
/// 2. Can he use it right now: how far and how long a drive, then the status in big plain
///    words, the access plates, and on freedom camps "Check the signs on site".
/// 3. Directions, the one flame button, pinned at the bottom.
/// 4. Quiet actions: Save, Call, Website, Share, Read more.
/// 5. The facts that exist: a walk's or a camp's figures, the station and Malin's logged
///    prices, hours for the week, what is there, the light, his note, the source.
/// 6. Nearby: what to see near a camp, where to sleep near anything else, measured from the
///    place itself. Rows push this same detail.
struct PlaceDetailView: View {
    let place: Place

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var sheet: DetailSheet?
    @State private var undoPrice: DieselPriceSnapshot?
    @State private var pushed: Place?
    @State private var appliedLaunch = false
    @State private var now = AppClock.now
    @State private var art: DetailArt

    init(place: Place) {
        self.place = place
        _art = State(initialValue: .forPlace(place))
    }

    enum DetailSheet: String, Identifiable {
        case logPrice
        case fillUp
        var id: String { rawValue }
    }

    var body: some View {
        let origin = model.origin
        DetailScaffold(
            name: place.name, kindLine: kindLine, art: art, distance: distance(from: origin),
            now: now, scrollTo: launchScrollTarget
        ) {
            content(now: now, origin: origin)
        } bottom: {
            VStack(spacing: 0) {
                UndoBar(message: undoPrice == nil ? nil : "Price deleted") {
                    if let undoPrice { store.restoreDieselPrice(undoPrice) }
                    withAnimation(Motion.change) { undoPrice = nil }
                }
                BottomBar {
                    GoButton(placeName: place.name) { Directions.open(place) }
                }
            }
        }
        .navigationDestination(item: $pushed) { PlaceDestination(place: $0) }
        .task(id: undoPrice) {
            guard undoPrice != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.change) { undoPrice = nil }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .logPrice: LogPriceSheet(place: place)
            case .fillUp: FillUpForm(mode: .new(placeID: place.id))
            }
        }
        .onAppear(perform: applyLaunchSheet)
        .task {
            // Open-now status and the light move with the clock: look again every half minute.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = AppClock.now
            }
        }
    }

    // MARK: Layout

    private func content(now: Date, origin: Coordinate?) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if hasUsableNow(now: now) { usableNow(now: now) }
            DetailActions(place: place)
            if let summary = place.sight?.summary {
                Text(summary)
                    .font(.body)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, Space.xxs)
            }
            if store.isSaved(place.id) {
                NoteCard(initial: store.savedPlace(place.id)?.note) { store.setNote($0, for: place.id) }
                    .transition(.opacity)
            }
            if let walk = place.sight?.walk {
                DetailSection(title: walk.type == .greatWalk ? "The Great Walk" : "The walk") {
                    FactsBlock(facts: WalkFigures.facts(walk), footnote: WalkFigures.footnote(walk))
                }
                .id(DetailAnchor.walk.rawValue)
            }
            if place.kind == .camp { campSection(now: now).id(DetailAnchor.camp.rawValue) }
            if place.kind == .fuel { fuelSection(now: now).id(DetailAnchor.fuel.rawValue) }
            hoursSection(now: now).id(DetailAnchor.hours.rawValue)
            if !place.facilities.isEmpty {
                DetailSection(title: "What is there") { FacilitiesGrid(facilities: place.facilities) }
                    .id(DetailAnchor.facilities.rawValue)
            }
            lightSection(now: now, origin: origin)
            aboutSection.id(DetailAnchor.contact.rawValue)
            nearby(now: now).id(DetailAnchor.nearby.rawValue)
            DetailSourceLine(lines: sourceLines).id(DetailAnchor.footer.rawValue)
        }
        .animation(Motion.change, value: store.isSaved(place.id))
    }

    /// "Waterfall, Taupō", "DOC campsite, Tongariro", "Snap Fitness": what it is and where,
    /// leaving out what the name already says.
    private var kindLine: String? {
        let what: String
        if place.kind.isDiscovery {
            what = place.discoveryLabel
        } else if let camp = place.camp {
            what = camp.displayName
        } else if let brand = place.brand, !place.name.localizedCaseInsensitiveContains(brand) {
            what = brand
        } else {
            what = place.kind.displayName
        }
        let whereabouts = [place.locality, place.region].compactMap { $0 }
            .first { !$0.isEmpty && !place.name.localizedCaseInsensitiveContains($0) }
        let line = Phrase.list([place.name.localizedCaseInsensitiveContains(what) ? nil : what, whereabouts])
        return line.isEmpty ? nil : line
    }

    // MARK: Can I use it now

    /// False when the data says nothing about using it now (most sights), so no empty block
    /// sits under the art.
    private func hasUsableNow(now: Date) -> Bool {
        showsStatus(now: now) || !accessPlates.isEmpty || place.campAdvisory != nil
    }

    private func showsStatus(now: Date) -> Bool {
        StatusPlate.kind(for: place.usableStatus(at: now), now: now) != .unknown || Self.expectsHours.contains(place.kind)
    }

    private func usableNow(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            status(now: now)
            if let advisory = place.campAdvisory {
                StatusBanner(
                    kind: .caution(advisory),
                    caption: "Freedom camping rules come from council bylaws and change. This is what \(place.source.dataName) data says, not a permit."
                )
            }
        }
    }

    private func distance(from origin: Coordinate?) -> DetailDistance? {
        guard let origin else { return nil }
        let meters = Geo.distance(origin, place.coordinate)
        let drive = DetailDrive(
            eta.driveTime(to: PlaceHit(place: place, distanceMeters: meters), from: origin),
            estimate: DriveTime.estimate(from: origin, to: place.coordinate).minutes, isSight: place.kind.isDiscovery
        )
        return DetailDistance(meters: meters, drive: drive.label, driveSymbol: drive.symbol)
    }

    @ViewBuilder
    private func status(now: Date) -> some View {
        let status = place.usableStatus(at: now)
        let kind = StatusPlate.kind(for: status, now: now)
        if showsStatus(now: now) {
            StatusBanner(kind: kind, caption: statusCaption(status: status, now: now))
        }
        let plates = accessPlates
        if !plates.isEmpty {
            HStack(spacing: Space.xs) {
                ForEach(plates, id: \.self) { StatusPlate($0) }
            }
            .padding(.horizontal, Space.xxs)
        }
    }

    /// Kinds whose opening hours matter enough to say when they are not known.
    private static let expectsHours: Set<PlaceKind> = [.gym, .supermarket, .toilet, .shower]

    private var accessPlates: [StatusPlate.Kind] {
        var plates: [StatusPlate.Kind] = []
        if place.camp?.type == .nzmca { plates.append(.membersOnly) }
        if place.isSelfContainedOnly { plates.append(.selfContainedOnly) }
        if let caution = StatusPlate.Kind.caution(for: place) { plates.append(caution) }
        return plates
    }

    private func statusCaption(status: OpenStatus, now: Date) -> String? {
        if let gym = place.gym {
            let chain = gym.isSimplicity == true ? "\(gym.chain.displayName) Simplicity" : gym.chain.displayName
            guard gym.access24h else { return "\(chain) members" }
            if let staffed = gym.staffedHours, let day = OpeningHours(staffed).day(containing: now), !day.isUnknown {
                return day.isClosed ? "\(chain) members, no staff today" : "\(chain) members. Staffed \(Format.dayHours(day))"
            }
            return "\(chain) members, at any hour"
        }
        if status == .unknown {
            return place.phone != nil || place.website != nil ? "Call or check the website before you go." : nil
        }
        if let day = place.openingHours?.day(containing: now), !day.isUnknown, !day.isAllDay, !day.isClosed {
            return "Today \(Format.dayHours(day))"
        }
        return nil
    }

    // MARK: Camp

    private func campSection(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if let camp = place.camp {
                DetailSection(title: "Staying here") {
                    FactsBlock(facts: campDetailFacts(camp))
                }
            }
        }
    }

    private func campDetailFacts(_ camp: CampInfo) -> DetailFacts {
        var detail = CampFigures.facts(camp)
        detail.rows += campFacts(camp)
        return detail
    }

    private func campFacts(_ camp: CampInfo) -> [FactList.Fact] {
        var facts: [FactList.Fact] = []
        if let text = camp.costText?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text != camp.costWord {
            facts.append(.init(symbol: "dollarsign.circle", title: "Cost, as the source gives it", value: text))
        }
        if camp.selfContainedOnly == false {
            facts.append(.init(symbol: "drop.triangle", title: "Vehicles", value: "Self-containment not required"))
        }
        if camp.type == .doc, let category = camp.docCategory {
            facts.append(.init(symbol: "leaf", title: "DOC category", value: "\(category) campsite"))
        }
        return facts
    }

    // MARK: Fuel

    private func fuelSection(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            DetailSection(title: "The station") {
                FactsBlock(facts: FuelFigures.facts(place))
            }
            DetailSection(title: "Your prices here") {
                DieselPriceCard(
                    place: place, now: now,
                    onLogPrice: { sheet = .logPrice },
                    onLogFillUp: { sheet = .fillUp },
                    onDeletePrice: { snapshot in withAnimation(Motion.change) { undoPrice = snapshot } }
                )
            }
        }
    }

    // MARK: Hours

    @ViewBuilder
    private func hoursSection(now: Date) -> some View {
        if let gym = place.gym, gym.access24h {
            if let staffed = gym.staffedHours {
                DetailSection(title: "Staffed hours", subtitle: "Members get in 24 hours a day") {
                    HoursCard(raw: staffed, now: now)
                }
            }
        } else if let hours = place.hours {
            DetailSection(title: place.kind == .camp ? "Office hours" : "Hours", subtitle: hoursNote) {
                HoursCard(raw: hours, now: now)
            }
        } else if Self.expectsHours.contains(place.kind) {
            DetailSection(title: "Hours") {
                Card {
                    EmptyState(
                        symbol: "clock.badge.questionmark",
                        title: "Hours not listed",
                        message: place.phone != nil ? "Call ahead to check." : "The map data does not give hours for this place."
                    )
                }
            }
        }
    }

    private var hoursNote: String? {
        if place.kind == .camp { return "As mapped. Call ahead if you will be late." }
        return place.kind.isDiscovery ? "As mapped. Check before a long drive." : nil
    }

    // MARK: The light

    @ViewBuilder
    private func lightSection(now: Date, origin: Coordinate?) -> some View {
        let facts = DetailLight.facts(for: place, now: now, origin: origin)
        if !facts.isEmpty {
            DetailSection(title: place.kind == .camp ? "Tonight here" : "The light") { FactList(facts: facts) }
        }
    }

    // MARK: About

    @ViewBuilder
    private var aboutSection: some View {
        let facts = aboutFacts
        if !facts.isEmpty {
            DetailSection(title: "About") { FactList(facts: facts) }
        }
    }

    private var aboutFacts: [FactList.Fact] {
        var facts: [FactList.Fact] = []
        if let height = place.sight?.heightMeters {
            facts.append(.init(symbol: "arrow.down.to.line", title: "Height", value: "\(height) m drop"))
        }
        switch place.sight?.fee {
        case .free?: facts.append(.init(symbol: "dollarsign.circle", title: "Entry", value: "Free"))
        case .paid?: facts.append(.init(symbol: "dollarsign.circle", title: "Entry", value: "Paid"))
        case .unknown?, nil: break
        }
        if let address = place.address, !address.isEmpty {
            let line = Phrase.list([address, place.locality == address ? nil : place.locality])
            facts.append(.init(symbol: "mappin.and.ellipse", title: "Address", value: line))
            if let region = place.region, region != place.locality { facts.append(.init(symbol: "map", title: "Region", value: region)) }
        } else {
            let area = [place.locality, place.region].compactMap { $0 }.filter { !$0.isEmpty }
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            if !area.isEmpty { facts.append(.init(symbol: "map", title: "Where", value: area.joined(separator: ", "))) }
        }
        if let phone = place.phone { facts.append(.init(symbol: "phone", title: "Phone", value: phone)) }
        if let website = place.website, let host = URL(string: website)?.host() {
            facts.append(.init(symbol: "safari", title: "Website", value: host.replacingOccurrences(of: "www.", with: "")))
        }
        if let note = place.note, note != place.sight?.summary {
            facts.append(.init(symbol: "text.quote", title: "From the source", value: note))
        }
        if place.kind.isDiscovery || place.address == nil {
            facts.append(.init(
                symbol: "location",
                title: place.kind == .walk ? "Track start, roughly" : "Position",
                value: String(format: "%.5f, %.5f", place.lat, place.lon)
            ))
        }
        return facts
    }

    // MARK: Nearby

    @ViewBuilder
    private func nearby(now: Date) -> some View {
        let group = DetailNearby.group(for: place, catalog: model.catalog, profile: model.profile)
        NearbySection(title: group.title, subtitle: "Measured from here", hits: group.hits, now: now) { pushed = $0 }
    }

    // MARK: Source

    private var sourceLines: [String] {
        var lines: [String] = []
        switch place.source {
        case .doc: lines.append("Details from the Department of Conservation, CC BY 4.0.")
        case .osm: lines.append("Map data from OpenStreetMap contributors, ODbL.")
        default: lines.append("Source: \(place.source.attribution).")
        }
        if let date = model.catalog.generatedDate { lines.append("Data from \(date).") }
        if place.sight?.wikipediaURL != nil { lines.append("Read more opens the Wikipedia article.") }
        return lines
    }

    // MARK: Launch options

    private var launchScrollTarget: String? {
        let options = LaunchOptions.current
        guard options.placeID == place.id else { return nil }
        return options.scrollTo.flatMap(DetailAnchor.init(rawValue:))?.rawValue
    }

    private func applyLaunchSheet() {
        guard !appliedLaunch else { return }
        appliedLaunch = true
        let options = LaunchOptions.current
        guard options.placeID == place.id, let raw = options.sheet else { return }
        sheet = DetailSheet(rawValue: raw)
    }
}

/// Sections a launch argument can scroll the detail screen to (`-sallyScrollTo`).
enum DetailAnchor: String {
    case walk, camp, fuel, hours, facilities, contact, nearby, footer
}

/// Where the data came from, quietly, at the foot of a detail.
struct DetailSourceLine: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(lines, id: \.self) { Text($0) }
        }
        .font(.footnote)
        .foregroundStyle(Color.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension DataSource {
    /// The data's owner in a sentence: "OpenStreetMap", "Department of Conservation".
    var dataName: String {
        switch self {
        case .osm: "OpenStreetMap"
        case .doc: "Department of Conservation"
        case .snap: "Snap Fitness"
        case .cityfitness: "CityFitness"
        case .council: "council"
        }
    }
}

extension PlaceCatalog {
    /// The day the bundled data was built, "15 December 2026", or nil.
    var generatedDate: String? {
        guard !generated.isEmpty else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_NZ")
        parser.timeZone = Calendar.newZealand.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: String(generated.prefix(10))) else { return nil }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_NZ")))
    }
}

import SallyCore
import SwiftUI
import UIKit

/// Detail for any place in the dataset, shared by every tab and reached by a zoom transition.
/// It reads like standing in front of the place's sign: the green board with its name and
/// distance, the status set large, quiet actions, then what the data knows, grouped by what
/// the place is for. Directions is the one green control, pinned to the bottom.
///
/// - Camps: the "Check the signs on site" advisory where it applies, type, cost, stay,
///   vehicle rule, booking, sites, and when it gets dark there.
/// - Fuel: diesel yes, no or not known, brand tier, unmanned, and the logged-price block.
/// - Gyms: member access (24 hours) with the staffed hours as the week.
struct PlaceDetailView: View {
    let place: Place

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var sheet: DetailSheet?
    @State private var copied = false
    @State private var undoPrice: DieselPriceSnapshot?
    @State private var appliedLaunch = false

    enum DetailSheet: String, Identifiable {
        case logPrice
        case fillUp
        var id: String { rawValue }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let now = AppClock.now
            ScrollViewReader { proxy in
                ScrollView {
                    content(now: now)
                        .padding(.horizontal, Space.screen)
                        .padding(.top, Space.xs)
                        .padding(.bottom, Space.lg)
                }
                .scrollIndicators(.hidden)
                .scrollEdgeBacking()
                .onAppear { applyLaunchOptions(proxy) }
            }
        }
        .background(Color.surface)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                UndoBar(message: undoPrice == nil ? nil : "Price deleted") {
                    if let undoPrice { store.restoreDieselPrice(undoPrice) }
                    withAnimation(Motion.change) { undoPrice = nil }
                }
                GoButton(placeName: place.name) { Directions.open(place) }
                    .padding(.horizontal, Space.screen)
                    .padding(.top, Space.xs)
                    .padding(.bottom, Space.xs)
                    .background(Color.surface)
            }
        }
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
    }

    // MARK: Layout

    @ViewBuilder
    private func content(now: Date) -> some View {
        let meters = model.origin.map { Geo.distance($0, place.coordinate) }
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.sm) {
                header(meters: meters)
                status(now: now)
            }
            actions
            if store.isSaved(place.id) {
                NoteCard(initial: store.savedPlace(place.id)?.note) { store.setNote($0, for: place.id) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if place.kind == .camp { campSection(now: now).id(DetailAnchor.camp) }
            if place.kind == .fuel { fuelSection(now: now).id(DetailAnchor.fuel) }
            hoursSection(now: now).id(DetailAnchor.hours)
            if !place.facilities.isEmpty {
                DetailSection(title: "Facilities") { FacilitiesGrid(facilities: place.facilities) }
                    .id(DetailAnchor.facilities)
            }
            aboutSection.id(DetailAnchor.contact)
            footer.id(DetailAnchor.footer)
        }
        .animation(Motion.change, value: store.isSaved(place.id))
    }

    private func header(meters: Double?) -> some View {
        SignBoard(items: [place]) { place in
            SignBoardRow(symbol: place.symbolName, label: boardLabel, name: place.name, meters: meters) {
                if let meters {
                    let drive = eta.driveTime(to: PlaceHit(place: place, distanceMeters: meters), from: model.origin)
                    Label(drive.label, systemImage: "car.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.signGreenLegendSecondary)
                        .labelStyle(TightLabelStyle())
                        .padding(.top, 3)
                }
            }
        }
    }

    // MARK: Status

    @ViewBuilder
    private func status(now: Date) -> some View {
        let status = place.usableStatus(at: now)
        let kind = StatusPlate.kind(for: status, now: now)
        if kind != .unknown || Self.expectsHours.contains(place.kind) {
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

    // MARK: Actions

    private var actions: some View {
        let saved = store.isSaved(place.id)
        return HStack(spacing: Space.xs) {
            ActionTile(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark", isOn: saved) {
                Haptics.commit()
                withAnimation(Motion.change) { _ = store.toggleSaved(place.id) }
            }
            if let phone = place.phone, let url = Self.telURL(phone) {
                ActionTile("Call", systemImage: "phone.fill") { openURL(url) }
                    .accessibilityHint(phone)
            }
            if let website = place.website, let url = URL(string: website) {
                ActionTile("Website", systemImage: "safari.fill") { openURL(url) }
                    .accessibilityHint(url.host() ?? website)
            }
            ActionTile(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = copyText
                Haptics.commit()
                withAnimation(Motion.change) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(Motion.change) { copied = false }
                }
            }
            .accessibilityLabel(copied ? "Copied" : copyTitle)
        }
    }

    private var addressLine: String? {
        let line = [place.address, place.locality].compactMap { $0 }.joined(separator: ", ")
        return line.isEmpty ? nil : line
    }

    private var copyTitle: String { addressLine == nil ? "Copy position" : "Copy address" }

    private var copyText: String {
        addressLine ?? String(format: "%.5f, %.5f", place.lat, place.lon)
    }

    static func telURL(_ phone: String) -> URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
    }

    // MARK: Camp

    @ViewBuilder
    private func campSection(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if let advisory = place.campAdvisory {
                CampAdvisoryCard(text: advisory, source: place.source.dataName)
            }
            DetailSection(title: "Staying here") {
                FactList(facts: campFacts(now: now))
            }
        }
    }

    private func campFacts(now: Date) -> [FactList.Fact] {
        var facts: [FactList.Fact] = []
        let camp = place.camp
        facts.append(.init(symbol: place.symbolName.replacingOccurrences(of: ".fill", with: ""), title: "Type", value: camp?.displayName ?? "Campsite"))
        if let camp {
            let cost = camp.costText.flatMap { $0.isEmpty ? nil : $0 } ?? (camp.fee == .unknown ? "Not known. Check on site." : camp.fee.displayName)
            facts.append(.init(symbol: "dollarsign.circle", title: "Cost", value: cost))
            if let nights = camp.maxStayNights {
                facts.append(.init(symbol: "moon", title: "Maximum stay", value: nights == 1 ? "1 night" : "\(nights) nights"))
            }
            switch camp.selfContainedOnly {
            case true?: facts.append(.init(symbol: "drop.triangle", title: "Vehicles", value: "Certified self-contained only"))
            case false?: facts.append(.init(symbol: "drop.triangle", title: "Vehicles", value: "Self-containment not required"))
            case nil: break
            }
            switch camp.bookingRequired {
            case true?: facts.append(.init(symbol: "calendar", title: "Booking", value: "Book ahead"))
            case false?: facts.append(.init(symbol: "calendar", title: "Booking", value: "No booking, first come first served"))
            case nil: break
            }
            if camp.type == .doc, let category = camp.docCategory {
                facts.append(.init(symbol: "leaf", title: "DOC category", value: "\(category) campsite"))
            }
            if let sites = camp.sites {
                facts.append(.init(symbol: "square.grid.2x2", title: "Sites", value: sites == 1 ? "1 site" : "\(sites) sites"))
            }
        }
        if let sun = Sun.times(on: now, at: place.coordinate) {
            facts.append(.init(
                symbol: "moon.stars",
                title: "Tonight here",
                value: "Dark at \(Format.time(sun.dusk)). Sunset \(Format.time(sun.sunset))"
            ))
        }
        return facts
    }

    // MARK: Fuel

    private func fuelSection(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            DetailSection(title: "Station") {
                FactList(facts: fuelFacts)
            }
            DetailSection(title: "Price") {
                DieselPriceCard(
                    place: place, now: now,
                    onLogPrice: { sheet = .logPrice },
                    onLogFillUp: { sheet = .fillUp },
                    onDeletePrice: { snapshot in withAnimation(Motion.change) { undoPrice = snapshot } }
                )
            }
        }
    }

    private var fuelFacts: [FactList.Fact] {
        var facts: [FactList.Fact] = []
        let diesel: String = switch place.fuel?.diesel {
        case true?: "Yes, sells diesel"
        case false?: "No diesel here"
        case nil: "Not known. The map data does not say."
        }
        facts.append(.init(symbol: "fuelpump", title: "Diesel", value: diesel))
        if let fuel = place.fuel {
            let brand = place.brand.map { "\($0), " } ?? ""
            facts.append(.init(symbol: "tag", title: "Brand", value: brand + fuel.tier.displayName.lowercased()))
            switch fuel.unmanned {
            case true?: facts.append(.init(symbol: "creditcard", title: "Paying", value: "Unmanned, pay at the pump"))
            case false?: facts.append(.init(symbol: "storefront", title: "Paying", value: "Staffed, with a shop"))
            case nil: break
            }
        }
        return facts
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
            DetailSection(title: "Hours") { HoursCard(raw: hours, now: now) }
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
        if let addressLine { facts.append(.init(symbol: "mappin.and.ellipse", title: "Address", value: addressLine)) }
        if let region = place.region, region != place.locality { facts.append(.init(symbol: "map", title: "Region", value: region)) }
        if let phone = place.phone { facts.append(.init(symbol: "phone", title: "Phone", value: phone)) }
        if let website = place.website, let host = URL(string: website)?.host() {
            facts.append(.init(symbol: "safari", title: "Website", value: host.replacingOccurrences(of: "www.", with: "")))
        }
        if let note = place.note { facts.append(.init(symbol: "text.quote", title: "From the source", value: note)) }
        return facts
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Source: \(place.source.attribution)")
            if let date = dataDate {
                Text("Data from \(date)")
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.inkSecondary)
        .padding(.horizontal, Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var dataDate: String? {
        let raw = model.catalog.generated
        guard !raw.isEmpty else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_NZ")
        parser.timeZone = Calendar.newZealand.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: String(raw.prefix(10))) else { return raw }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_NZ")))
    }

    /// The board's small label: what the place is, unless the name already says it.
    private var boardLabel: String {
        if let camp = place.camp { return camp.displayName }
        if let brand = place.brand, !place.name.localizedCaseInsensitiveContains(brand) { return brand }
        return place.kind.displayName
    }

    // MARK: Launch options

    private func applyLaunchOptions(_ proxy: ScrollViewProxy) {
        guard !appliedLaunch else { return }
        appliedLaunch = true
        let options = LaunchOptions.current
        guard options.placeID == place.id else { return }
        if let raw = options.sheet { sheet = DetailSheet(rawValue: raw) }
        if let anchor = options.scrollTo.flatMap(DetailAnchor.init(rawValue:)) {
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                proxy.scrollTo(anchor, anchor: .top)
            }
        }
    }
}

/// Sections a launch argument can scroll the detail screen to (`-sallyScrollTo`).
enum DetailAnchor: String {
    case camp, fuel, hours, facilities, contact, footer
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

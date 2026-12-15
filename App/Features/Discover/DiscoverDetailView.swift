import SallyCore
import SwiftUI
import UIKit

/// Detail for a thing worth seeing: the brown sign with its name and the green distance plate,
/// then what makes it worth the stop. Walks get DOC's facts laid out as a trail sign would
/// (time, length, grade, dogs) and when to start to be back in daylight; lookouts and beaches
/// get the sunset; everything gets Save, "Read more" on Wikipedia when there is an article,
/// the DOC page for DOC tracks, and where the data came from. Directions is the one green
/// control, pinned to the bottom.
struct DiscoverDetailView: View {
    let place: Place

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var copied = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let now = AppClock.now
            ScrollView {
                content(now: now)
                    .padding(.horizontal, Space.screen)
                    .padding(.top, Space.xs)
                    .padding(.bottom, Space.lg)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeBacking()
        }
        .background(Color.surface)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GoButton(placeName: place.name) { Directions.open(place) }
                .padding(.horizontal, Space.screen)
                .padding(.vertical, Space.xs)
                .background(Color.surface)
        }
    }

    private func content(now: Date) -> some View {
        let meters = model.origin.map { Geo.distance($0, place.coordinate) }
        return VStack(alignment: .leading, spacing: Space.lg) {
            header(meters: meters)
            if let summary = place.sight?.summary ?? place.note {
                Text(summary)
                    .font(.body)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, Space.xxs)
            }
            actions
            if store.isSaved(place.id) {
                NoteCard(initial: store.savedPlace(place.id)?.note) { store.setNote($0, for: place.id) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if let walk = place.sight?.walk {
                DetailSection(title: walk.type == .greatWalk ? "The Great Walk" : "The walk") {
                    WalkFactsCard(walk: walk)
                }
            }
            lightSection(now: now, meters: meters)
            if let hours = place.hours {
                DetailSection(title: "Hours", subtitle: "As mapped. Check before a long drive.") {
                    HoursCard(raw: hours, now: now)
                }
            }
            otherFacts
            footer
        }
        .animation(Motion.change, value: store.isSaved(place.id))
    }

    // MARK: Header

    private func header(meters: Double?) -> some View {
        let stacked = dynamicTypeSize >= .accessibility1
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.sm))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.xs))
        return SignBoard(items: [place], sheeting: .brown) { place in
            layout {
                HStack(alignment: .top, spacing: Space.sm) {
                    ScenicTile(symbol: place.discoverySymbol, size: .md)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place.discoveryLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.signBrownLegendSecondary)
                        Text(place.name)
                            .signFont(.legend)
                            .foregroundStyle(Color.signWhite)
                            .fixedSize(horizontal: false, vertical: true)
                        Group {
                            if stacked {
                                VStack(alignment: .leading, spacing: Space.xxs) { headerFacts(meters: meters, wraps: true) }
                            } else {
                                FlowLayout(spacing: Space.sm, lineSpacing: Space.xxs) { headerFacts(meters: meters, wraps: false) }
                            }
                        }
                        .padding(.top, 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                if let meters {
                    DistancePlate(meters: meters)
                        .padding(.leading, stacked ? ServiceTile.Size.md.side * 1.35 + Space.sm : 0)
                }
            }
            .padding(.vertical, 14)
        }
    }

    @ViewBuilder
    private func headerFacts(meters: Double?, wraps: Bool) -> some View {
        if let meters {
            let drive = DiscoverDrive(
                eta.driveTime(to: PlaceHit(place: place, distanceMeters: meters), from: model.origin), meters: meters
            )
            Label(drive.label, systemImage: drive.symbol).labelStyle(BoardFactStyle(wraps: wraps))
        }
        if let whereabouts {
            Label(whereabouts, systemImage: "mappin.and.ellipse").labelStyle(BoardFactStyle(wraps: wraps))
        }
    }

    /// "Taupō, Waikato", or just the region when the locality is the name.
    private var whereabouts: String? {
        let parts = [place.locality, place.region].compactMap { $0 }.filter { !$0.isEmpty }
        let unique = parts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return unique.isEmpty ? nil : unique.joined(separator: ", ")
    }

    // MARK: Actions

    private var actions: some View {
        let saved = store.isSaved(place.id)
        return HStack(spacing: Space.xs) {
            ActionTile(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark", isOn: saved) {
                Haptics.commit()
                withAnimation(Motion.change) { _ = store.toggleSaved(place.id) }
            }
            if let url = place.sight?.wikipediaURL {
                ActionTile("Read more", systemImage: "book.fill") { openURL(url) }
                    .accessibilityLabel("Read more on Wikipedia")
            }
            if let website = place.website, let url = URL(string: website) {
                ActionTile(place.source == .doc ? "DOC page" : "Website", systemImage: "safari.fill") { openURL(url) }
                    .accessibilityHint(url.host() ?? website)
            }
            ActionTile(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = String(format: "%.5f, %.5f", place.lat, place.lon)
                Haptics.commit()
                withAnimation(Motion.change) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(Motion.change) { copied = false }
                }
            }
            .accessibilityLabel(copied ? "Copied" : "Copy position")
        }
    }

    // MARK: The light

    @ViewBuilder
    private func lightSection(now: Date, meters: Double?) -> some View {
        let facts = lightFacts(now: now, meters: meters)
        if !facts.isEmpty {
            DetailSection(title: "The light") { FactList(facts: facts) }
        }
    }

    /// Sun times at the place itself, and what they mean for this kind of stop.
    private func lightFacts(now: Date, meters: Double?) -> [FactList.Fact] {
        guard !place.isIndoorSight, let today = Sun.times(on: now, at: place.coordinate) else { return [] }
        let isNight = now >= today.dusk
        let sun = isNight ? (Sun.times(on: now.addingTimeInterval(86_400), at: place.coordinate) ?? today) : today
        let day = isNight ? "Tomorrow" : (now < today.sunrise ? "This morning" : "Today")
        var facts: [FactList.Fact] = []
        facts.append(.init(
            symbol: "sun.horizon",
            title: day,
            value: "Sunrise \(Format.time(sun.sunrise)), sunset \(Format.time(sun.sunset)), dark by \(Format.time(sun.dusk))"
        ))
        if place.kind == .walk, let minutes = place.walkMinutesThereAndBack {
            let drive = meters.map { Geo.roughDriveMinutes(distanceMeters: $0) } ?? 0
            let latestStart = sun.dusk.addingTimeInterval(-Double(minutes) * 60)
            let oneWay = place.sight?.walk?.route == .oneWay
            let span = "\(Format.span(minutes: minutes))\(oneWay ? " there and back" : "")"
            let value: String
            if isNight || now < today.sunrise {
                value = "Walking it takes about \(span). Start by \(Format.time(latestStart)) to finish in daylight."
            } else if now.addingTimeInterval(Double(drive) * 60) <= latestStart {
                value = "Start by \(Format.time(latestStart)) to finish in daylight. Walking it takes about \(span)."
            } else {
                let tomorrow = Sun.times(on: now.addingTimeInterval(86_400), at: place.coordinate)
                let light = tomorrow.map { " Tomorrow it is light from \(Format.time($0.sunrise))." } ?? ""
                value = "Too late to start today: it takes about \(span).\(light)"
            }
            facts.append(.init(symbol: "figure.hiking", title: "Daylight for the walk", value: value))
        }
        return facts
    }

    // MARK: Other facts

    @ViewBuilder
    private var otherFacts: some View {
        let facts = otherFactList
        if !facts.isEmpty {
            DetailSection(title: "About") { FactList(facts: facts) }
        }
    }

    private var otherFactList: [FactList.Fact] {
        var facts: [FactList.Fact] = []
        if let height = place.sight?.heightMeters {
            facts.append(.init(symbol: "arrow.down.to.line", title: "Height", value: "\(height) m drop"))
        }
        switch place.sight?.fee {
        case .free?: facts.append(.init(symbol: "dollarsign.circle", title: "Entry", value: "Free"))
        case .paid?: facts.append(.init(symbol: "dollarsign.circle", title: "Entry", value: "Paid"))
        case .unknown?, nil: break
        }
        if let whereabouts {
            facts.append(.init(symbol: "map", title: "Where", value: whereabouts))
        }
        facts.append(.init(
            symbol: "location",
            title: place.kind == .walk ? "Track start, roughly" : "Position",
            value: String(format: "%.5f, %.5f", place.lat, place.lon)
        ))
        return facts
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch place.source {
            case .doc: Text("Track details from the Department of Conservation, CC BY 4.0.")
            case .osm: Text("Map data from OpenStreetMap contributors, ODbL.")
            default: Text("Source: \(place.source.attribution)")
            }
            if place.sight?.wikipediaURL != nil {
                Text("Read more opens the Wikipedia article in Safari.")
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A walk's facts as a trail sign sets them: time large in Overpass, then length, grade and
/// the dog rule, in a two-column grid (one column at the largest text sizes).
private struct WalkFactsCard: View {
    let walk: WalkInfo

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let cells = self.cells
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Space.md, alignment: .topLeading),
            count: dynamicTypeSize >= .accessibility1 ? 1 : 2
        )
        Card(padding: Space.md) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: Space.md) {
                ForEach(cells, id: \.title) { cell in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(cell.title, systemImage: cell.symbol)
                            .font(.footnote)
                            .foregroundStyle(Color.inkSecondary)
                            .labelStyle(TightIconLabelStyle())
                        Text(cell.value)
                            .signFont(.figure)
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let note = cell.note {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Color.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            if let text = walk.durationText, walk.minMinutes == nil, walk.minDays == nil {
                Text("DOC says: \(text)")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.top, Space.sm)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private struct Cell {
        let symbol: String
        let title: String
        let value: String
        var note: String?
    }

    private var cells: [Cell] {
        var cells: [Cell] = []
        if let duration = walk.durationSummary, walk.minMinutes != nil || walk.minDays != nil {
            cells.append(Cell(symbol: "clock", title: "Time", value: duration, note: walk.route?.displayName))
        } else if let route = walk.route {
            cells.append(Cell(symbol: "arrow.triangle.swap", title: "Route", value: route.displayName))
        }
        if let distance = walk.distanceText {
            cells.append(Cell(symbol: "ruler", title: "Length", value: distance))
        }
        if let grade = walk.difficulty {
            let hardest = walk.maxDifficulty.flatMap { $0 != grade ? "Parts \($0.displayName.lowercased())" : nil }
            cells.append(Cell(symbol: "figure.hiking", title: "Grade", value: grade.displayName, note: hardest))
        }
        if let dogs = walk.dogs {
            cells.append(Cell(symbol: "dog.fill", title: "Dogs", value: dogs.shortName))
        }
        return cells
    }
}

private extension DogAccess {
    /// Short enough to sit large: "No", "On a leash", "Under control", "Permit only".
    var shortName: String {
        switch self {
        case .no: "No dogs"
        case .onLeash: "On a leash"
        case .underControl: "Allowed"
        case .permitOnly: "Permit only"
        }
    }
}

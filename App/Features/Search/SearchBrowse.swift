import SallyCore
import SwiftUI

/// Search with nothing typed: the index page of a travel guide. Each entry already answers
/// its question before a tap.
///
/// - The eight needs as one ruled index: the four essentials set large, the top-ups smaller
///   under them, each with the best place and how far.
/// - Your places: the nearest few of his own, when he has any.
/// - Places to see by kind, led by a real photo of the nearest one Sally has a picture of.
/// - The Google Maps import, while nothing has come in from it yet.
struct SearchBrowse: View {
    let zoom: Namespace.ID
    let open: (SearchRoute) -> Void

    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @State private var see: [SeeEntry] = []
    @State private var yours: YourPlaces?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                OriginLabel()
                    .padding(.horizontal, Space.xxs)
                NeedIndex { open(.category($0)) }
            }
            .padding(.horizontal, Space.screen)

            if let yours, yours.total > 0 {
                YourPlacesSection(yours: yours, zoom: zoom, open: open)
                    .padding(.horizontal, Space.screen)
            }

            if !see.isEmpty {
                PlacesToSee(entries: see) { open(.discover($0)) }
            }

            if yours != nil, store.importedPinCount() == 0 {
                ImportInvite { open(.importGoogleMaps) }
                    .padding(.horizontal, Space.screen)
            }
        }
        .task(id: SeeKey(origin: model.origin, data: model.dataState)) {
            guard model.dataState == .ready, let origin = model.origin else {
                see = []
                return
            }
            let entries = await SeeEntry.make(catalog: model.catalog, origin: origin, photoIDs: SeeEntry.photoIDs)
            guard !Task.isCancelled else { return }
            see = entries
        }
        .task(id: YoursKey(revision: store.revision, origin: model.origin, data: model.dataState)) {
            guard model.dataState == .ready else { return }
            let total = model.savedItems(in: store).count
            let nearby = model.savedNearest(in: store, within: SavedScope.nearbyRadius, limit: 3)
            let nearest = nearby.isEmpty ? model.savedNearest(in: store, limit: 1).first : nil
            yours = YourPlaces(total: total, nearby: nearby, nearest: nearest)
        }
    }
}

/// Origin rounded to about 1 km: the index does not need to follow every metre.
private struct SeeKey: Equatable {
    let lat: Int?
    let lon: Int?
    let data: AppModel.DataState

    init(origin: Coordinate?, data: AppModel.DataState) {
        lat = origin.map { Int(($0.lat * 100).rounded()) }
        lon = origin.map { Int(($0.lon * 100).rounded()) }
        self.data = data
    }
}

private struct YoursKey: Equatable {
    let revision: Int
    let origin: Coordinate?
    let data: AppModel.DataState
}

// MARK: - The needs

/// The eight needs as the index of a guide: one ruled line each, in order. The four
/// essentials are set large with their pictogram on an ink disc; the top-ups follow smaller.
/// Each line names the best place and how far it is, and opens the category's list.
private struct NeedIndex: View {
    let open: (PlaceCategory) -> Void

    @Environment(AppModel.self) private var model

    private static let essentials: [PlaceCategory] = [.shower, .sleep, .food, .diesel]
    private static let topUps: [PlaceCategory] = [.toilet, .showers, .water, .dump]

    var body: some View {
        let hasOrigin = model.origin != nil
        VStack(spacing: 0) {
            ForEach(Self.essentials) { category in
                NeedLine(category: category, best: model.hits(for: category).first, hasOrigin: hasOrigin, weight: .essential) {
                    open(category)
                }
                NeedRule(strong: category == Self.essentials.last)
            }
            ForEach(Self.topUps) { category in
                NeedLine(category: category, best: model.hits(for: category).first, hasOrigin: hasOrigin, weight: .topUp) {
                    open(category)
                }
                if category != Self.topUps.last { NeedRule(strong: false) }
            }
        }
    }
}

/// One entry in the index: pictogram, the need in Gabarito, the best place, its distance.
private struct NeedLine: View {
    enum Weight {
        /// Shower, sleep, food, diesel: large, the pictogram on an ink disc.
        case essential
        /// Toilets, showers, water, dump stations: one size down, the pictogram bare.
        case topUp
    }

    let category: PlaceCategory
    let best: PlaceHit?
    let hasOrigin: Bool
    let weight: Weight
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                pictogram
                    .frame(width: NeedRule.textInset - Space.xxs - Space.sm)
                words
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let best { distance(best.distanceMeters) }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.ruleStrong)
            }
            .padding(.vertical, weight == .essential ? Space.sm : Space.xxs)
            .padding(.horizontal, Space.xxs)
            .frame(minHeight: weight == .essential ? 64 : HitTarget.minimum)
            .contentShape(.rect)
        }
        .buttonStyle(PlaceRowStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Shows the list")
        .accessibilityAddTraits(.isButton)
    }

    /// An essential sets its place under the need; a top-up runs it on after the need, on
    /// one line.
    @ViewBuilder
    private var words: some View {
        switch weight {
        case .essential:
            VStack(alignment: .leading, spacing: 1) {
                Text(category.title)
                    .lettering(.legend)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Text(placeLine)
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }
        case .topUp:
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(category.title)
                    .lettering(.label)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(placeLine)
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var pictogram: some View {
        switch weight {
        case .essential:
            Image(systemName: category.pictogram)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.sunlight)
                .frame(width: 40, height: 40)
                .background(Color.keyInk, in: .circle)
        case .topUp:
            Image(systemName: category.pictogram)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.textSecondary)
        }
    }

    @ViewBuilder
    private func distance(_ meters: Double) -> some View {
        switch weight {
        case .essential:
            DistanceLegend(meters: meters, style: .row)
        case .topUp:
            let parts = Format.distanceParts(meters)
            HStack(alignment: .firstTextBaseline, spacing: Space.hair) {
                Text(parts.value)
                    .lettering(.label)
                    .contentTransition(.numericText(value: meters))
                Text(parts.unit)
                    .lettering(.rowDistanceUnit)
                    .foregroundStyle(Color.textSecondary)
            }
            .foregroundStyle(Color.textPrimary)
            .fixedSize()
            .animation(Motion.numeral, value: parts.value)
        }
    }

    private var placeLine: String {
        guard let place = best?.place else { return hasOrigin ? Essential.nothingNearby : "No location yet" }
        return weight == .topUp ? Self.topUpName(place.name, category: category) : place.name
    }

    /// Many top-ups are named for what they are, "Drinking water, Wellington"; beside the
    /// need's own name only the place part is worth reading. Real names stay whole.
    private static func topUpName(_ name: String, category: PlaceCategory) -> String {
        let parts = name.split(separator: ", ", maxSplits: 1)
        guard parts.count == 2,
              let lead = category.title.split(separator: " ").first,
              parts[0].localizedCaseInsensitiveContains(lead.prefix(4))
        else { return name }
        return String(parts[1])
    }

    private var accessibilityText: String {
        guard let best else { return "\(category.title), \(placeLine.lowercased())" }
        return "\(category.title), \(best.place.name), \(DistanceLegend.spoken(best.distanceMeters))"
    }
}

/// The rule under an index line, from the text edge to the end. The strong one closes the
/// essentials, full width.
private struct NeedRule: View {
    /// Where the words start: the ink disc's column and its gap.
    static let textInset: CGFloat = Space.xxs + 40 + Space.sm

    let strong: Bool

    var body: some View {
        Rectangle()
            .fill(strong ? Color.ruleStrong : Color.rule)
            .frame(height: 1)
            .padding(.leading, strong ? 0 : Self.textInset)
    }
}

// MARK: - Your places

/// His own places for the browse page, worked out off the view.
private struct YourPlaces: Equatable {
    let total: Int
    let nearby: [SavedItemHit]
    /// The nearest one, wherever it is, when nothing is near.
    let nearest: SavedItemHit?
}

/// His own places: how many, and the nearest few as rows that open each one. "See all" opens
/// the whole collection.
private struct YourPlacesSection: View {
    let yours: YourPlaces
    let zoom: Namespace.ID
    let open: (SearchRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader("Your places", count: yours.total, actionTitle: "See all") { open(.saved) }
            if !yours.nearby.isEmpty {
                Card {
                    ForEach(Array(yours.nearby.enumerated()), id: \.element.id) { index, hit in
                        if index > 0 { CardDivider() }
                        SavedItemRow(hit: hit) { open(hit.item.route) }
                            .matchedTransitionSource(id: hit.item.zoomSource, in: zoom)
                    }
                }
            } else if let nearest = yours.nearest {
                Text("None within 50 km. The nearest is \(nearest.item.name), \(distanceWords(nearest)).")
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.xxs)
            }
        }
    }

    private func distanceWords(_ hit: SavedItemHit) -> String {
        (hit.item.isApproximate ? "about " : "") + Format.distance(hit.distanceMeters)
    }
}

// MARK: - Places to see

/// One kind of thing to see near here, for the browse page: how many, and the one to show.
nonisolated struct SeeEntry: Identifiable, Sendable {
    let kind: PlaceKind
    let reach: DiscoverReach
    /// How many of this kind are in `reach`, capped at `DiscoverSnapshot.countCap`.
    let count: Int
    /// The nearest one with a photo, else the best one.
    let lead: PlaceHit
    let hasPhoto: Bool
    var id: PlaceKind { kind }

    /// Place ids that have a bundled photo, read once.
    @MainActor static let photoIDs = Set(PhotoCatalog.shared.photos.map(\.placeID))

    /// Every kind with something in reach, in `DiscoverSnapshot.kindOrder`, except that the
    /// first kind with a photo leads. Looks within an hour, further out where there is
    /// nothing that close.
    @concurrent
    static func make(catalog: PlaceCatalog, origin: Coordinate, photoIDs: Set<String>) async -> [SeeEntry] {
        var entries: [SeeEntry] = []
        for kind in DiscoverSnapshot.kindOrder {
            var reach = DiscoverReach.hour
            var hits = catalog.discover(near: origin, within: reach.radiusMeters, kinds: [kind], limit: DiscoverSnapshot.countCap)
            while hits.isEmpty, let wider = reach.wider {
                reach = wider
                hits = catalog.discover(near: origin, within: reach.radiusMeters, kinds: [kind], limit: DiscoverSnapshot.countCap)
            }
            let outings = hits.filter(\.place.suitsADayOut)
            guard let best = outings.first ?? hits.first else { continue }
            let pictured = outings.filter { photoIDs.contains($0.place.id) }.min { $0.distanceMeters < $1.distanceMeters }
            entries.append(SeeEntry(kind: kind, reach: reach, count: hits.count, lead: pictured ?? best, hasPhoto: pictured != nil))
        }
        if let index = entries.firstIndex(where: \.hasPhoto), index > 0 {
            entries.insert(entries.remove(at: index), at: 0)
        }
        return entries
    }

    /// "38 within an hour", "300+ within 200 km".
    var countLine: String {
        let shown = count >= DiscoverSnapshot.countCap ? "\(DiscoverSnapshot.countCap)+" : count.formatted()
        return "\(shown) \(reach.shortPhrase)"
    }
}

/// The kinds of things to see: the first big, with its photo across the width; the rest on
/// a strip of smaller cards that scrolls sideways.
private struct PlacesToSee: View {
    let entries: [SeeEntry]
    let open: (PlaceKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader("Places to see")
                .padding(.horizontal, Space.screen)
            if let first = entries.first {
                Button { open(first.kind) } label: { SeeLeadCard(entry: first) }
                    .buttonStyle(.pressable)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.label(first))
                    .accessibilityHint("Shows the list")
                    .accessibilityAddTraits(.isButton)
                    .padding(.horizontal, Space.screen)
            }
            if entries.count > 1 {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Space.sm) {
                        ForEach(entries.dropFirst()) { entry in
                            Button { open(entry.kind) } label: { SeeCard(entry: entry) }
                                .buttonStyle(.pressable)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Self.label(entry))
                                .accessibilityHint("Shows the list")
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, Space.screen, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
        }
    }

    private static func label(_ entry: SeeEntry) -> String {
        "\(entry.kind.pluralName), \(entry.countLine). Nearest pictured: \(entry.lead.place.name), \(DistanceLegend.spoken(entry.lead.distanceMeters))"
    }
}

/// The leading kind: its photo across the width, then the kind in big lettering, the place
/// in the picture with its distance, and the photographer.
private struct SeeLeadCard: View {
    let entry: SeeEntry

    var body: some View {
        let photo = PhotoCatalog.shared.photo(for: entry.lead.place.id).map { PhotoSubject(place: entry.lead.place, bundled: $0) }
        VStack(alignment: .leading, spacing: 0) {
            SeePicture(entry: entry, photo: photo, glyph: 56)
                .frame(height: 228)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.kind.pluralName)
                        .lettering(.title)
                    Spacer(minLength: Space.sm)
                    Text(entry.countLine)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.paperDim)
                }
                Text("\(entry.lead.place.name), \(Format.distance(entry.lead.distanceMeters))")
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let photo, let credit = PlacePictures.shared.credit(for: photo) {
                    Text(credit)
                        .font(.caption)
                        .foregroundStyle(Color.paperDim)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.sm)
            .padding(.bottom, Space.md)
        }
        .foregroundStyle(Color.paper)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.keyInk)
        .clipShape(.rect(cornerRadius: Radius.panel, style: .continuous))
        .contentShape(.rect(cornerRadius: Radius.panel, style: .continuous))
    }
}

/// A smaller kind on the sideways strip.
private struct SeeCard: View {
    let entry: SeeEntry

    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 176

    var body: some View {
        let photo = PhotoCatalog.shared.photo(for: entry.lead.place.id).map { PhotoSubject(place: entry.lead.place, bundled: $0) }
        VStack(alignment: .leading, spacing: 0) {
            SeePicture(entry: entry, photo: photo, glyph: 36)
                .frame(height: 132)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.kind.pluralName)
                    .lettering(.legend)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(entry.countLine)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.paperDim)
                    .lineLimit(1)
                Text(photo.flatMap(PlacePictures.shared.photographer(for:)).map { "Photo: \($0)" } ?? entry.lead.place.name)
                    .font(.caption2)
                    .foregroundStyle(Color.paperDim)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            .padding(Space.sm)
        }
        .foregroundStyle(Color.paper)
        .frame(width: width, alignment: .leading)
        .background(Color.keyInk)
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
    }
}

/// The photo of the entry's lead place, or its pictogram in sunlight on a raised ink.
private struct SeePicture: View {
    let entry: SeeEntry
    let photo: PhotoSubject?
    let glyph: CGFloat

    var body: some View {
        if let photo {
            PhotoImage(subject: photo)
        } else {
            Color.keyInkRaised
                .overlay {
                    Image(systemName: entry.kind.symbolName)
                        .font(.system(size: glyph, weight: .bold))
                        .foregroundStyle(Color.sunlight)
                }
        }
    }
}

/// The way to bring his Google Maps lists in, with Sally parked beside it.
private struct ImportInvite: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .center, spacing: Space.md) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Bring your Google Maps lists")
                        .lettering(.heading)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Want to go, favourites and starred places, nearest first, with or without signal.")
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SprinterMark(width: 96)
            }
            InkButton("Import from Google Maps", systemImage: "square.and.arrow.down", action: action)
        }
        .padding(Space.md)
        .background(Color.panel, in: .rect(cornerRadius: Radius.panel, style: .continuous))
    }
}

nonisolated extension DiscoverReach {
    /// For counts: "within 25 km", "within an hour", "within 200 km".
    var shortPhrase: String {
        switch self {
        case .around: "within 25 km"
        case .hour: "within an hour"
        case .further: "within 200 km"
        }
    }
}

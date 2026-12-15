import SallyCore
import SwiftUI

/// A card along the foot of the map: the place's photo or its pictogram, its name in
/// Gabarito, whether it is usable now, how far and how long a drive, and the flame disc.
/// Big and few-worded. Tapping the card opens the place; the disc opens directions.
///
/// The map cannot be explored by touch with VoiceOver, so each card says everything its
/// marker shows.
struct PlaceCard: View {
    let spot: MapSpot
    /// From him; nil with no location.
    let meters: Double?
    let drive: DriveTime?
    let stock: Panel<EmptyView>.Stock
    /// The light the map is in, for a place drawn as its own small poster.
    let light: LandLight
    let now: Date
    let open: () -> Void
    let go: () -> Void

    static let height: CGFloat = 148
    private static let artWidth: CGFloat = 104

    var body: some View {
        Button(action: open) {
            HStack(spacing: 0) {
                art
                    .frame(width: Self.artWidth)
                    .frame(maxHeight: .infinity)
                    .clipped()
                text
                    .padding(.leading, Space.md)
                    .padding(.trailing, Space.sm)
                    .padding(.vertical, Space.sm)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(height: Self.height)
            .foregroundStyle(stock.text)
            .background(stock.fill)
            .clipShape(.rect(cornerRadius: Radius.panel, style: .continuous))
            .contentShape(.rect(cornerRadius: Radius.panel, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Shows details")
        .overlay(alignment: .bottomTrailing) {
            GoButton(placeName: spot.name, style: .compact, action: go)
                .padding(Space.sm)
        }
        .artTypeLimit()
        .accessibilityElement(children: .contain)
        .prefetchesPhoto(of: spot.place)
    }

    // MARK: Art

    @ViewBuilder
    private var art: some View {
        if let place = spot.place, let photo = PhotoCatalog.shared.photo(for: place.id) {
            PhotoImage(subject: PhotoSubject(place: place, bundled: photo))
        } else {
            CardLand(spot: spot, light: light, size: CGSize(width: Self.artWidth, height: Self.height), stock: stock)
        }
    }

    // MARK: Words

    private var text: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(spot.name)
                .lettering(.legend)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            status
            if let advisory = spot.place?.campAdvisory {
                Label(advisory, systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(AdvisoryLabelStyle(stock: stock))
            }
            Spacer(minLength: 0)
            distance
                .padding(.trailing, HitTarget.minimum + Space.xs)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch line {
        case .plate(let kind):
            StatusPlate(kind, context: stock == .ink ? .ink : .paper)
        case .words(let words):
            Text(words)
                .font(.subheadline)
                .foregroundStyle(stock.secondaryText)
                .lineLimit(1)
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var distance: some View {
        if let meters {
            let parts = Format.distanceParts(meters)
            HStack(alignment: .firstTextBaseline, spacing: Space.hair) {
                if spot.isApproximate {
                    Text("about").font(.subheadline.weight(.semibold)).padding(.trailing, 3)
                }
                Text(parts.value).lettering(.rowDistance)
                Text(parts.unit).lettering(.rowDistanceUnit).foregroundStyle(stock.secondaryText)
                if let drive {
                    Text(drive.label)
                        .font(.subheadline)
                        .foregroundStyle(stock.secondaryText)
                        .padding(.leading, Space.xs)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    // MARK: What it says

    private enum Line {
        case plate(StatusPlate.Kind)
        case words(String)
    }

    /// One line about using it now: open or closed when the data knows, else what kind of
    /// place it is and what it costs.
    private var line: Line? {
        switch spot.target {
        case .saved(let item):
            return item.primaryListName.map(Line.words)
        case .place(let place):
            if let camp = place.camp {
                if camp.type == .nzmca { return .plate(.membersOnly) }
                if place.isSelfContainedOnly { return .words(Phrase.list([camp.shortCostAndType, "self-contained only"])) }
                return .words(camp.shortCostAndType)
            }
            if let caution = StatusPlate.Kind.caution(for: place) { return .plate(caution) }
            let kind = StatusPlate.kind(for: place.usableStatus(at: now), now: now)
            if kind != .unknown { return .plate(kind) }
            return place.quietSubtitle().map(Line.words)
        }
    }

    private var lineText: String? {
        switch line {
        case .plate(let kind): StatusPlate(kind).text
        case .words(let words): words
        case nil: nil
        }
    }

    private var accessibilityText: String {
        var parts = [spot.name]
        if let place = spot.place { parts.append(place.kind.displayName.lowercased()) }
        if let lineText { parts.append(lineText) }
        if let meters {
            let spoken = Format.distanceSpoken(meters)
            parts.append(spot.isApproximate ? "about \(spoken)" : spoken)
        }
        if let drive { parts.append("\(drive.label) drive") }
        if let advisory = spot.place?.campAdvisory { parts.append(advisory) }
        return parts.joined(separator: ", ")
    }
}

/// The legal line on freedom camps: a sunlight triangle and quiet words.
private struct AdvisoryLabelStyle: LabelStyle {
    let stock: Panel<EmptyView>.Stock

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
                .font(.caption.weight(.bold))
                .foregroundStyle(stock == .ink ? Color.sunlight : Color.keyInk)
            configuration.title
                .font(.footnote.weight(.semibold))
                .foregroundStyle(stock.secondaryText)
                .lineLimit(1)
        }
    }
}

/// A place with no photo, drawn as its own small poster of the land there in the map's light,
/// with its pictogram standing on it. Flat ink until the art is painted (off the main thread,
/// then cached), then a short fade.
private struct CardLand: View {
    let spot: MapSpot
    let light: LandLight
    let size: CGSize
    let stock: Panel<EmptyView>.Stock
    @State private var art: CGImage?

    var body: some View {
        ZStack {
            stock == .ink ? Color.keyInkRaised : Color.paperRule
            if let art {
                Image(decorative: art, scale: 3)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
            ServiceTile(symbol: spot.symbol, size: .md, tone: art == nil ? (stock == .ink ? .lamp : .ink) : .ink)
                .offset(y: size.height * 0.12)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .task(id: Key(id: spot.id, mood: light.mood)) {
            let subject = PosterSubject(id: spot.id, name: spot.name, coordinate: spot.coordinate)
            let image = await LandSnapshot.image(subject: subject, light: light, size: size, scale: 3)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.crossfade) { art = image }
        }
    }

    private struct Key: Hashable {
        let id: String
        let mood: LandLight.Mood
    }
}

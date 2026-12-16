import SallyCore
import SwiftUI

/// Where a row sits in its card, so a card can be built from separate list rows (which is
/// what lets each row swipe on its own) and still read as one card with one rule.
enum CardSegment {
    case only, first, middle, last

    static func at(_ index: Int, of count: Int) -> CardSegment {
        switch (index, count) {
        case (_, 1): .only
        case (0, _): .first
        case (count - 1, _): .last
        default: .middle
        }
    }

    var roundsTop: Bool { self == .only || self == .first }
    var roundsBottom: Bool { self == .only || self == .last }

    var shape: UnevenRoundedRectangle {
        let top = roundsTop ? Radius.card : 0
        let bottom = roundsBottom ? Radius.card : 0
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
            topTrailingRadius: top, style: .continuous
        )
    }
}

/// The raised fill and rule of one segment of a card. The border is a full rounded
/// rectangle stretched past the open edges and clipped, so segments join without seams.
private struct CardSegmentBackground: View {
    let segment: CardSegment

    var body: some View {
        let reach = Radius.card * 2
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(Color.panel)
            .strokeBorder(Color.rule, lineWidth: 1)
            .padding(.top, segment.roundsTop ? 0 : -reach)
            .padding(.bottom, segment.roundsBottom ? 0 : -reach)
            .clipShape(Rectangle())
    }
}

/// A `SavedItemRow` as one segment of a card in the Your places list.
struct SavedListRow: View {
    let item: SavedItem
    /// Nil when there is no origin to measure from.
    let meters: Double?
    let segment: CardSegment
    /// The list filter in force, so the second line does not repeat it.
    var hiding: String?
    var onGo: (() -> Void)?
    let action: () -> Void

    var body: some View {
        SavedItemRow(item: item, meters: meters, hiding: hiding, onGo: onGo, action: action)
            .overlay(alignment: .top) {
                if !segment.roundsTop { CardDivider() }
            }
            .background { CardSegmentBackground(segment: segment) }
            .clipShape(segment.shape)
            .contentShape(.dragPreview, segment.shape)
            .contentShape(.contextMenuPreview, segment.shape)
    }
}

/// The nearest few on one ink panel, the screen's one big thing: each name in lettering, the
/// list it is on, the distance ("about" when the position is rough) and the way to go.
struct SavedLeadPanel: View {
    let hits: [SavedItemHit]
    let open: (SavedItem) -> Void

    var body: some View {
        Panel(padding: Space.xs) {
            VStack(spacing: 0) {
                ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                    if index > 0 {
                        Rectangle().fill(Color.keyInkRule).frame(height: 1)
                            .padding(.leading, Space.xs + 52 + Space.sm)
                    }
                    SavedLeadRow(hit: hit) { open(hit.item) }
                }
            }
        }
        .artTypeLimit()
    }
}

private struct SavedLeadRow: View {
    let hit: SavedItemHit
    let open: () -> Void

    var body: some View {
        let item = hit.item
        HStack(spacing: Space.xxs) {
            Button(action: open) {
                HStack(alignment: .center, spacing: Space.sm) {
                    tile
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .lettering(.legend)
                            .foregroundStyle(Color.paper)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.paperDim)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 0) {
                        if item.isApproximate {
                            Text("about")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.paperDim)
                        }
                        DistanceLegend(meters: hit.distanceMeters)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel((item.isApproximate ? "About " : "") + DistanceLegend.spoken(hit.distanceMeters))
                }
                .padding(.leading, Space.xs)
                .padding(.vertical, Space.sm)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows details")
            if Directions.isAvailable(for: item) {
                GoButton(placeName: item.name, style: .row) { Directions.open(item) }
                    .padding(.trailing, Space.xxs)
            }
        }
    }

    /// Its photo, or its pictogram lit like a lamp on the ink.
    @ViewBuilder
    private var tile: some View {
        if let place = hit.item.place, let photo = PhotoCatalog.shared.photo(for: place.id) {
            PhotoImage(subject: PhotoSubject(place: place, bundled: photo))
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .accessibilityHidden(true)
        } else {
            ServiceTile(symbol: hit.item.symbol, size: .md, tone: .lamp)
        }
    }

    private var label: String {
        if let list = hit.item.primaryListName { return list }
        return hit.item.place?.kind.displayName ?? "Saved"
    }
}

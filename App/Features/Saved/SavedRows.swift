import SallyCore
import SwiftUI

/// Where a row sits in its card, so a card can be built from separate list rows (which is
/// what lets each row swipe on its own) and still read as one card with one hairline.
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

/// The raised fill and hairline of one segment of a card. The border is a full rounded
/// rectangle stretched past the open edges and clipped, so segments join without seams.
struct CardSegmentBackground: View {
    let segment: CardSegment

    var body: some View {
        let reach = Radius.card * 2
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(Color.surfaceRaised)
            .strokeBorder(Color.hairline, lineWidth: 1)
            .padding(.top, segment.roundsTop ? 0 : -reach)
            .padding(.bottom, segment.roundsBottom ? 0 : -reach)
            .clipShape(Rectangle())
    }
}

/// A row in the Saved list: pictogram tile, name, which lists it is in (or its address),
/// Malin's note and Google tags when there are any, the distance ("about" when the position
/// is approximate) and a trailing Go. The row opens the detail; Go opens the maps app.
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
        HStack(spacing: 0) {
            Button(action: action) { content }
                .buttonStyle(PlaceRowStyle())
                .accessibilityHint("Shows details")
            if let onGo {
                GoButton(placeName: item.name, style: .compact, action: onGo)
                    .padding(.trailing, Space.xs)
            }
        }
        .overlay(alignment: .top) {
            if !segment.roundsTop { CardDivider() }
        }
        .background { CardSegmentBackground(segment: segment) }
        .clipShape(segment.shape)
        .contentShape(.dragPreview, segment.shape)
        .contentShape(.contextMenuPreview, segment.shape)
    }

    private var content: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            PlaceTile(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(item.isUnnamed ? Color.inkSecondary : Color.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let second = secondLine {
                    Text(second)
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                        .lineLimit(1)
                }
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.subheadline)
                        .italic()
                        .foregroundStyle(Color.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 1)
                }
                if !item.tags.isEmpty {
                    TagPlates(tags: item.tags)
                        .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let meters {
                distance(meters)
            }
        }
        .padding(.leading, Space.md)
        .padding(.trailing, onGo == nil ? Space.md : Space.xs)
        .padding(.vertical, Space.sm)
        .frame(minHeight: HitTarget.minimum)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func distance(_ meters: Double) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            if item.isApproximate {
                Text("about")
                    .font(.caption)
                    .foregroundStyle(Color.inkSecondary)
                    .accessibilityHidden(true)
            }
            DistanceLegend(meters: meters, style: .row)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((item.isApproximate ? "About " : "") + DistanceLegend.spoken(meters))
    }

    private var secondLine: String? {
        let lists = item.listNames.filter { $0 != hiding }
        if !lists.isEmpty { return lists.joined(separator: ", ") }
        if let address = item.address, !address.isEmpty { return address }
        if item.place != nil { return item.subtitle }
        return nil
    }
}

/// Google tags as small hairline plates on one line; the rest summarised as "+2".
struct TagPlates: View {
    let tags: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((1...min(tags.count, 4)).reversed(), id: \.self) { shown in
                HStack(spacing: Space.xxs) {
                    ForEach(tags.prefix(shown), id: \.self) { plate($0) }
                    if shown < tags.count { plate("+\(tags.count - shown)") }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tags: \(tags.joined(separator: ", "))")
    }

    private func plate(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.inkSecondary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: Radius.plate, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1))
    }
}

/// One destination on the Saved sign board: Google pictogram, which list, the name in sign
/// legend, the distance on the name's baseline with a small "about" above it when the
/// position is rough, and the arrow to go.
struct SavedBoardRow: View {
    let item: SavedItem
    let meters: Double
    let onOpen: () -> Void
    let onGo: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center, spacing: Space.xxs) {
            Button(action: onOpen) {
                Group {
                    if dynamicTypeSize >= .xxLarge { stacked } else { inline }
                }
                .padding(.vertical, 13)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows details")
            GoButton(placeName: item.name, style: .onSign, action: onGo)
        }
    }

    private var inline: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            PlaceTile(item: item, size: .md)
            VStack(alignment: .leading, spacing: 2) {
                label
                name.lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            distance
        }
    }

    private var stacked: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            PlaceTile(item: item, size: .md)
            VStack(alignment: .leading, spacing: 2) {
                // As on the Now board: label and distance share a line while both fit
                // whole, otherwise the distance takes its own line.
                // At the board's largest size (`signLimit`) the row is measured wider than it
                // is drawn, so ViewThatFits would keep the shared line and squeeze the label.
                if dynamicTypeSize >= .signLimit {
                    labelOverDistance
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .lastTextBaseline) {
                            label.fixedSize()
                            Spacer(minLength: Space.xs)
                            distance.fixedSize()
                        }
                        labelOverDistance
                    }
                }
                name
            }
        }
    }

    private var labelOverDistance: some View {
        VStack(alignment: .leading, spacing: 2) {
            label
            distance
        }
    }

    private var label: some View {
        Text(labelText)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.signGreenLegendSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var name: some View {
        Text(item.name)
            .signFont(.legend)
            .foregroundStyle(Color.signWhite)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var distance: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if item.isApproximate {
                Text("about")
                    .signFont(.rowDistanceUnit)
                    .foregroundStyle(Color.signGreenLegendSecondary)
            }
            DistanceLegend(meters: meters)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((item.isApproximate ? "About " : "") + DistanceLegend.spoken(meters))
    }

    private var labelText: String {
        if let list = item.primaryListName { return list }
        return item.place?.kind.displayName ?? "Saved"
    }
}

/// Search within Saved: a quiet raised field with a clear button.
struct SavedSearchField: View {
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.inkSecondary)
                .accessibilityHidden(true)
            TextField(typeSize.isAccessibilitySize ? "Search saved" : "Search saved places, notes and tags", text: $text)
                .accessibilityLabel("Search saved places, notes and tags")
                .focused(focus)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .foregroundStyle(Color.ink)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.inkSecondary)
                        .frame(width: 32, height: HitTarget.minimum)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .transition(.opacity)
            }
        }
        .font(.body)
        .padding(.leading, Space.sm)
        .padding(.trailing, Space.xxs)
        .frame(minHeight: HitTarget.minimum)
        .background(Color.surfaceRaised, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.hairline, lineWidth: 1))
        .animation(Motion.change, value: text.isEmpty)
    }
}

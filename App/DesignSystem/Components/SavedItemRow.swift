import SallyCore
import SwiftUI

/// A row for anything of his: a dataset place he saved or one of his own pins. Same anatomy
/// as `PlaceRow` (tile, name, quiet second line, distance, trailing Go) so the two kinds read
/// as one collection, plus what is his own: which lists it is in, his note, his Google tags.
///
/// ```swift
/// SavedItemRow(hit: hit, onGo: { Directions.open(hit.item) }) { open(hit.item) }
/// SavedItemRow(item: pin)            // an unplaced pin: no distance, no Go
/// ```
/// With no `action` the row is plain content rather than a button. An approximate position
/// reads "about 3 km".
struct SavedItemRow: View {
    let item: SavedItem
    /// Nil when there is nothing to measure from, or the pin is not placed.
    var meters: Double?
    /// A list the screen is already filtered to, so the second line does not repeat it.
    var hiding: String?
    var onGo: (() -> Void)?
    var action: (() -> Void)?

    init(hit: SavedItemHit, hiding: String? = nil, onGo: (() -> Void)? = nil, action: (() -> Void)? = nil) {
        self.init(item: hit.item, meters: hit.distanceMeters, hiding: hiding, onGo: onGo, action: action)
    }

    init(item: SavedItem, meters: Double? = nil, hiding: String? = nil, onGo: (() -> Void)? = nil, action: (() -> Void)? = nil) {
        self.item = item
        self.meters = meters
        self.hiding = hiding
        self.onGo = onGo
        self.action = action
    }

    var body: some View {
        HStack(spacing: 0) {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(PlaceRowStyle())
                    .accessibilityHint("Shows details")
            } else {
                content
            }
            if let onGo {
                GoButton(placeName: item.name, style: .row, action: onGo)
                    .padding(.trailing, Space.xs)
            }
        }
    }

    private var content: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            PlaceTile(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(item.isUnnamed ? Color.textSecondary : Color.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let second = secondLine {
                    Text(second)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                }
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.subheadline)
                        .italic()
                        .foregroundStyle(Color.textPrimary)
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
                    .foregroundStyle(Color.textSecondary)
            }
            DistanceLegend(meters: meters, style: .row)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((item.isApproximate ? "About " : "") + DistanceLegend.spoken(meters))
    }

    /// Which lists it is in (less the one on screen), else its address, else what it is.
    private var secondLine: String? {
        let lists = item.listNames.filter { $0 != hiding }
        if !lists.isEmpty { return lists.joined(separator: ", ") }
        if let address = item.address, !address.isEmpty { return address }
        if item.place != nil { return item.subtitle }
        return nil
    }
}

/// Google tags as small rule plates on one line; the rest summarised as "+2".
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
            .foregroundStyle(Color.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: Radius.plate, style: .continuous).strokeBorder(Color.rule, lineWidth: 1))
    }
}

#Preview("Saved rows") {
    let place = Place(id: "p", kind: .camp, name: "Reids Farm", lat: -38.66, lon: 176.08, source: .osm)
    Card {
        SavedItemRow(hit: SavedItemHit(item: SavedItem(place: place, note: "Busy by 5 pm"), distanceMeters: 2_700), onGo: {}, action: {})
    }
    .padding()
    .background(Color.ground)
}

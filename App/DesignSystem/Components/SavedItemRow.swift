import SallyCore
import SwiftUI

/// A row for anything in Saved: a dataset place or one of Malin's own pins. Same anatomy as
/// `PlaceRow` (tile, name, quiet second line, distance, trailing Go) so the two kinds read as
/// one collection.
///
/// ```swift
/// SavedItemRow(hit: hit, onGo: { Directions.open(hit.item) }) { open(hit.item) }
/// SavedItemRow(item: pin)            // an unplaced pin: no distance, no Go, not tappable
/// ```
/// With no `action` the row is plain content rather than a button. An approximate position
/// reads "about 3 km".
struct SavedItemRow: View {
    let item: SavedItem
    var meters: Double?
    var onGo: (() -> Void)?
    var action: (() -> Void)?

    init(hit: SavedItemHit, onGo: (() -> Void)? = nil, action: (() -> Void)? = nil) {
        self.item = hit.item
        self.meters = hit.distanceMeters
        self.onGo = onGo
        self.action = action
    }

    init(item: SavedItem) {
        self.item = item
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
            if let onGo, item.coordinate != nil {
                GoButton(placeName: item.name, style: .compact, action: onGo)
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
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let meters {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                    if item.isApproximate {
                        Text("about")
                            .font(.footnote)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    DistanceLegend(meters: meters, style: .row)
                }
            }
        }
        .padding(.leading, Space.md)
        .padding(.trailing, onGo == nil || item.coordinate == nil ? Space.md : Space.xs)
        .padding(.vertical, Space.sm)
        .frame(minHeight: HitTarget.minimum)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Saved rows") {
    let place = Place(id: "p", kind: .camp, name: "Reids Farm", lat: -38.66, lon: 176.08, source: .osm)
    Card {
        SavedItemRow(hit: SavedItemHit(item: SavedItem(place: place, note: nil), distanceMeters: 2_700), onGo: {}, action: {})
    }
    .padding()
    .background(Color.surface)
}

import SallyCore
import SwiftUI

/// The standard list row on quiet surfaces: a small service tile, the place name in SF with a
/// quiet second line and status plate, and the distance right-aligned in Gabarito. Place rows
/// usually sit inside a `Card`, separated by `CardDivider`.
///
/// ```swift
/// PlaceRow(hit: hit, now: now) { openDetail(hit) }
/// PlaceRow(hit: hit, now: now, detail: "about 12 min", action: { ... })
/// PlaceRow(hit: hit, now: now, onGo: { Directions.open(hit.place) }) { ... }  // trailing Go
/// ```
/// The whole row is one button with a 44 pt minimum height; give it a `matchedTransitionSource`
/// to zoom into the detail screen.
struct PlaceRow: View {
    let place: Place
    let meters: Double
    /// Optional quiet text after the subtitle, for example a drive time.
    var detail: String?
    var status: StatusPlate.Kind?
    /// When set, a compact Go control trails the row and opens directions directly.
    var onGo: (() -> Void)?
    var action: () -> Void

    /// A row for a hit, with the status worked out for `now`. Gyms use member hours.
    init(hit: PlaceHit, now: Date, detail: String? = nil, onGo: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.place = hit.place
        self.meters = hit.distanceMeters
        self.detail = detail
        let kind = StatusPlate.kind(for: hit.place.usableStatus(at: now), now: now)
        self.status = kind == .unknown ? nil : kind
        self.onGo = onGo
        self.action = action
    }

    init(
        place: Place, meters: Double, detail: String? = nil, status: StatusPlate.Kind? = nil,
        onGo: (() -> Void)? = nil, action: @escaping () -> Void
    ) {
        self.place = place
        self.meters = meters
        self.detail = detail
        self.status = status
        self.onGo = onGo
        self.action = action
    }

    var body: some View {
        HStack(spacing: 0) {
            rowButton
            if let onGo {
                GoButton(placeName: place.name, style: .row, action: onGo)
                    .padding(.trailing, Space.xs)
            }
        }
        .prefetchesPhoto(of: place)
    }

    private var rowButton: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.sm) {
                PlaceTile(place: place)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if !secondLine.isEmpty {
                        Text(secondLine)
                            .font(.subheadline)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }
                    if let status {
                        StatusPlate(status)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DistanceLegend(meters: meters, style: .row)
            }
            .padding(.leading, Space.md)
            .padding(.trailing, onGo == nil ? Space.md : Space.xs)
            .padding(.vertical, Space.sm)
            .frame(minHeight: HitTarget.minimum)
            .contentShape(.rect)
        }
        .buttonStyle(PlaceRowStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows details")
    }

    private var secondLine: String {
        Phrase.list([place.quietSubtitle(alsoShown: status.map { [StatusPlate($0).text] } ?? []), detail])
    }
}

/// Shared by `PlaceRow` and `SavedItemRow`. Rows highlight on touch down with the pressed surface, and scale a hair, so a long list
/// stays calm.
struct PlaceRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.panelPressed : Color.clear)
            .animation(configuration.isPressed ? nil : Motion.release, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Haptics.tap() }
            }
    }
}

#Preview("Place rows") {
    let place = Place(
        id: "snap:1", kind: .gym, name: "Snap Fitness Christchurch - Upper Riccarton", brand: "Snap Fitness",
        lat: 0, lon: 0, locality: "Upper Riccarton", hours: "24/7", source: .snap
    )
    let toilet = Place(id: "osm:1", kind: .toilet, name: "Public toilets", lat: 0, lon: 0, locality: "Taupō", source: .osm)
    ScrollView {
        Card {
            PlaceRow(place: place, meters: 2_400, detail: "6 min", status: .open("Open 24 hours")) {}
            CardDivider()
            PlaceRow(place: toilet, meters: 650) {}
        }
        .padding()
    }
    .background(Color.ground)
}

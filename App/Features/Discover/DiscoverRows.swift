import SallyCore
import SwiftUI

/// A thing worth seeing on a quiet surface: brown scenic tile, the name, what it is and its
/// one fact ("Short walk, 45 min return, easy"), his list when it is on one, and the distance
/// in Overpass. Same anatomy as `PlaceRow`, so lists across the app read alike.
struct DiscoverRow: View {
    let hit: PlaceHit
    var listNote: String?
    /// Quiet extra words for the second line, for example "Too long to start today".
    var aside: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.sm) {
                ScenicTile(symbol: hit.place.discoverySymbol, size: .sm)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.place.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(secondLine)
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                        .lineLimit(2)
                    if let listNote {
                        Label(listNote, systemImage: "flag.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.ink)
                            .labelStyle(TightIconLabelStyle())
                            .padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DistanceLegend(meters: hit.distanceMeters, style: .row)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minHeight: HitTarget.minimum)
            .contentShape(.rect)
        }
        .buttonStyle(PlaceRowStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows details")
    }

    private var secondLine: String {
        let place = hit.place
        var parts = [place.discoveryLabel]
        if let fact = place.discoveryFact { parts.append(Phrase.lowercasedLead(fact)) }
        if place.discoveryFact == nil, let locality = place.locality, !place.name.contains(locality) {
            parts.append(locality)
        }
        if let aside { parts.append(aside) }
        return Phrase.list(parts)
    }
}

/// Icon and words a little tighter than the system label, for small notes in rows.
struct TightIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// "On your lists nearby": his own Google Maps pins and the things worth seeing he saved, in
/// reach, nearest first, as a sideways strip of small cards. Pins keep their blue service
/// tiles (they are mostly places to eat and drink: motorist services, on a road sign).
struct DiscoverListsStrip: View {
    let hits: [SavedItemHit]
    let open: (SavedItem) -> Void

    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = 176
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Space.xs) {
                ForEach(hits) { hit in
                    Button { open(hit.item) } label: { card(hit) }
                        .buttonStyle(.pressable)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Shows details")
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, Space.screen)
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }

    private func card(_ hit: SavedItemHit) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        let layout = dynamicTypeSize >= .accessibility1
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.xs))
        return VStack(alignment: .leading, spacing: Space.xs) {
            layout {
                if hit.item.place?.kind.isDiscovery == true, let place = hit.item.place {
                    ScenicTile(symbol: place.discoverySymbol, size: .sm)
                } else {
                    PlaceTile(item: hit.item)
                }
                if dynamicTypeSize < .accessibility1 { Spacer(minLength: 0) }
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                    if hit.item.isApproximate {
                        Text("about")
                            .font(.caption)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    DistanceLegend(meters: hit.distanceMeters, style: .row)
                }
            }
            Text(hit.item.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(2, reservesSpace: true)
            Text(caption(hit.item))
                .font(.footnote)
                .foregroundStyle(Color.inkSecondary)
                .lineLimit(1)
        }
        .padding(Space.sm)
        .frame(width: cardWidth, alignment: .leading)
        .background(Color.surfaceRaised, in: shape)
        .overlay(shape.strokeBorder(Color.hairline, lineWidth: 1))
        .contentShape(shape)
    }

    private func caption(_ item: SavedItem) -> String {
        if let place = item.place { return "Saved, \(place.discoveryLabel.lowercased())" }
        return item.listNames.first ?? "Your pin"
    }
}

/// Selectable chips for the reach: "Around here", "Within an hour", "Further".
struct ReachChips: View {
    @Binding var reach: DiscoverReach

    var body: some View {
        ChipRow(inset: Space.screen) {
            ForEach(DiscoverReach.allCases) { option in
                Chip(option.title, isSelected: reach == option) {
                    withAnimation(Motion.change) { reach = option }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How far to look")
    }
}

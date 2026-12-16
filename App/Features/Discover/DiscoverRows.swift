import SallyCore
import SwiftUI

/// A thing worth seeing on a quiet surface: its photo when Sally has one (else its
/// pictogram), the name, what it is and its one fact ("Short walk, 45 min return, easy"),
/// his list when it is on one, and the distance. Same anatomy as `PlaceRow`, so lists across
/// the app read alike.
struct DiscoverRow: View {
    let hit: PlaceHit
    var listNote: String?
    /// Quiet extra words for the second line, for example "Too long to start today".
    var aside: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.sm) {
                PlaceTile(place: hit.place)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hit.place.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(hit.place.discoveryLine(aside: aside))
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(2)
                    if let listNote {
                        Label(listNote, systemImage: "flag.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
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
        .prefetchesPhoto(of: hit.place)
    }
}

/// The best thing of a kind near here, big: its photo across the width when Sally has one,
/// the name in poster lettering, what it is and how far, and Directions.
struct DiscoverLead: View {
    let hit: PlaceHit
    let open: () -> Void

    var body: some View {
        let photo = PhotoCatalog.shared.photo(for: hit.place.id).map { PhotoSubject(place: hit.place, bundled: $0) }
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    if let photo {
                        PhotoImage(subject: photo)
                            .frame(height: 220)
                            .frame(maxWidth: .infinity)
                    } else {
                        Color.keyInkRaised
                            .frame(height: 120)
                            .overlay {
                                Image(systemName: hit.place.discoverySymbol)
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundStyle(Color.sunlight)
                            }
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(hit.place.name)
                            .lettering(.title)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                            DistanceLegend(meters: hit.distanceMeters)
                            Text(hit.place.discoveryLine(aside: nil))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.paperDim)
                                .lineLimit(2)
                        }
                    }
                    .padding([.horizontal, .top], Space.md)
                    .padding(.bottom, Space.sm)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows details")

            GoButton(placeName: hit.place.name) { Directions.open(hit.place) }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.xxs)
                .padding(.bottom, photo == nil ? Space.md : Space.xxs)
            if let photo {
                PhotoCredit(subject: photo, color: .paperDim)
                    .padding(.horizontal, Space.md)
                    .padding(.bottom, Space.xxs)
            }
        }
        .foregroundStyle(Color.paper)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.keyInk)
        .clipShape(.rect(cornerRadius: Radius.panel, style: .continuous))
        .prefetchesPhoto(of: hit.place)
    }
}

private extension Place {
    /// What it is and its one fact, or where it is: "Short walk, 45 min return, easy".
    func discoveryLine(aside: String?) -> String {
        var parts = [discoveryLabel]
        if let fact = discoveryFact { parts.append(Phrase.lowercasedLead(fact)) }
        if discoveryFact == nil, let locality, !name.contains(locality) {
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

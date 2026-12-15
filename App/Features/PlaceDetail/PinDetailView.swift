import MapKit
import SallyCore
import SwiftUI

/// Detail for one of Malin's own pins (imported from Google Maps or shared in): the sign with
/// its name and distance, which of his Google lists it came from, his note, and the way back
/// to Google Maps.
///
/// A pin whose position was decoded from a Google link is only roughly placed (up to a few
/// km off), so its distance reads "about" and its Directions open the original Google Maps
/// link, or a name search in the chosen maps app, never the approximate point.
///
/// Push it with the pin's key: `PinDetailView(key: item.pinKey)`.
struct PinDetailView: View {
    let key: String

    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if let pin = store.pin(key: key) {
                content(SavedItem(pin: pin), googleURL: pin.googleURL.flatMap(URL.init(string:)), pin: pin)
            } else {
                EmptyState(symbol: "mappin.slash", title: "Pin removed", message: "This pin is no longer in your saved places.")
                    .frame(maxHeight: .infinity)
            }
        }
        .background(Color.surface)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ item: SavedItem, googleURL: URL?, pin: SavedPin) -> some View {
        var meters: Double?
        if let origin = model.origin, let coordinate = item.coordinate { meters = Geo.distance(origin, coordinate) }
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.sm) {
                    SignBoard(items: [item]) { item in
                        SignBoardRow(symbol: item.symbol, label: boardLabel(item), name: item.name, meters: meters) {
                            detailLine(item, meters: meters)
                        }
                    }
                    if item.isApproximate || item.coordinate == nil {
                        positionNote(item)
                    }
                }

                if !item.listNames.isEmpty {
                    DetailSection(title: "From your Google lists") {
                        ListPlates(names: item.listNames)
                    }
                }

                NoteCard(initial: item.note) { store.setNote($0, forPin: key) }

                if let googleURL {
                    SecondaryButton("Open in Google Maps", systemImage: "map", trailingSymbol: "arrow.up.right") {
                        openURL(googleURL)
                    }
                }

                if let address = pin.address, !address.isEmpty {
                    FactList(facts: [.init(symbol: "mappin.and.ellipse", title: "Address", value: address)])
                }

                Text(sourceLine(pin))
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.horizontal, Space.xxs)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.lg)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if Directions.isAvailable(for: item) {
                GoButton(placeName: item.name) { Directions.open(item) }
                    .padding(.horizontal, Space.screen)
                    .padding(.vertical, Space.xs)
                    .background(Color.surface)
            }
        }
    }

    @ViewBuilder
    private func detailLine(_ item: SavedItem, meters: Double?) -> some View {
        if let meters {
            let drive = DriveTime.estimate(meters: meters)
            Label(drive.label, systemImage: "car.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.signGreenLegendSecondary)
                .labelStyle(TightLabelStyle())
                .padding(.top, 3)
        }
    }

    private func positionNote(_ item: SavedItem) -> some View {
        Label {
            Text(item.coordinate == nil
                 ? "Not placed yet. Sally places it when there is signal; until then Directions searches by name."
                 : "Position worked out from the Google link, so it can be a few km off. Directions open Google's own link.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "scope")
        }
        .font(.subheadline)
        .foregroundStyle(Color.inkSecondary)
        .padding(.horizontal, Space.xxs)
    }

    private func boardLabel(_ item: SavedItem) -> String {
        item.isApproximate ? "Your pin, about here" : "Your pin"
    }

    private func sourceLine(_ pin: SavedPin) -> String {
        let source: String = switch pin.source {
        case .googleSavedList: "Imported from a Google Maps saved list"
        case .googleStarred: "Imported from your starred Google Maps places"
        case .googleLabeled: "Imported from your labelled Google Maps places"
        case .googleShare: "Shared in from Google Maps"
        case .manual: "Dropped in Sally"
        }
        return "\(source), \(pin.createdAt.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_NZ"))))."
    }
}

/// The Google lists a pin came from, as small hairline plates that wrap.
private struct ListPlates: View {
    let names: [String]

    var body: some View {
        FlowLayout(spacing: Space.xs) {
            ForEach(names, id: \.self) { name in
                Label(name, systemImage: "list.bullet")
                    .labelStyle(TightLabelStyle())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Color.surfaceRaised, in: .capsule)
                    .overlay(Capsule().strokeBorder(Color.hairline, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension SavedItem {
    /// The pin key when this is one of Malin's own pins, for `PinDetailView`.
    var pinKey: String? {
        if case .pin(let key) = source { key } else { nil }
    }
}

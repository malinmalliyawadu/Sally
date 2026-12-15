import SallyCore
import SwiftUI

/// The detail for one of Malin's own pins (imported from Google Maps or shared in), in the
/// same anatomy as every place: its poster, how far, the way back to Google Maps, his note,
/// the places to sleep near it, and Directions.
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
    @State private var pushed: Place?

    var body: some View {
        Group {
            if let pin = store.pin(key: key) {
                content(SavedItem(pin: pin), pin: pin, now: AppClock.now)
            } else {
                EmptyState(symbol: "mappin.slash", title: "Pin removed", message: "This pin is no longer in your saved places.")
                    .frame(maxHeight: .infinity)
                    .background(Color.ground)
            }
        }
        .navigationDestination(item: $pushed) { PlaceDestination(place: $0) }
    }

    private func content(_ item: SavedItem, pin: SavedPin, now: Date) -> some View {
        let art: DetailArt = item.coordinate.map { .poster(id: "pin:\(key)", coordinate: $0) } ?? .blank
        let distance: DetailDistance? = if let origin = model.origin, let coordinate = item.coordinate {
            DetailDistance(
                meters: Geo.distance(origin, coordinate), isApproximate: item.isApproximate,
                drive: DriveTime.estimate(from: origin, to: coordinate).label
            )
        } else {
            nil
        }
        return DetailScaffold(name: item.name, kindLine: kindLine(item), art: art, distance: distance, now: now) {
            VStack(alignment: .leading, spacing: Space.xl) {
                whereItIs(item)
                actions(item)
                NoteCard(initial: item.note) { store.setNote($0, forPin: key) }
                if let address = pin.address, !address.isEmpty {
                    DetailSection(title: "About") {
                        FactList(facts: [.init(symbol: "mappin.and.ellipse", title: "Address", value: address)])
                    }
                }
                if let coordinate = item.coordinate {
                    let group = DetailNearby.sleep(near: coordinate, catalog: model.catalog, profile: model.profile)
                    NearbySection(
                        title: group.title, subtitle: item.isApproximate ? "Measured from about here" : "Measured from here",
                        hits: group.hits, now: now
                    ) { pushed = $0 }
                }
                DetailSourceLine(lines: [sourceLine(pin)])
            }
        } bottom: {
            if Directions.isAvailable(for: item) {
                BottomBar {
                    GoButton(placeName: item.name) { Directions.open(item) }
                }
            }
        }
    }

    /// "On your Want to go list", or "Your pin".
    private func kindLine(_ item: SavedItem) -> String {
        guard !item.listNames.isEmpty else { return "Your pin" }
        let names = item.listNames.formatted(.list(type: .and).locale(Locale(identifier: "en_NZ")))
        return "On your \(names) \(item.listNames.count == 1 ? "list" : "lists")"
    }

    // MARK: Where it is

    @ViewBuilder
    private func whereItIs(_ item: SavedItem) -> some View {
        if item.isApproximate || item.coordinate == nil {
            StatusBanner(kind: .caution(positionTitle(item)), caption: positionCaption(item))
        }
    }

    private func positionTitle(_ item: SavedItem) -> String {
        item.coordinate == nil ? "Not placed yet" : "Placed roughly"
    }

    private func positionCaption(_ item: SavedItem) -> String {
        item.coordinate == nil
            ? "Sally places it when there is signal. Until then Directions searches by name."
            : "Worked out from the Google link, so it can be a few km off. Directions open Google's own link."
    }

    // MARK: Actions

    private func actions(_ item: SavedItem) -> some View {
        let googleURL = item.googleURL.flatMap(URL.init(string:))
        let shareURL = item.isApproximate || item.coordinate == nil
            ? googleURL
            : item.coordinate.flatMap { DetailActions.shareURL(name: item.name, at: $0) }
        return HStack(spacing: Space.xs) {
            if let googleURL {
                ActionTile("Google Maps", systemImage: "map.fill") { openURL(googleURL) }
                    .accessibilityLabel("Open in Google Maps")
            }
            if let shareURL {
                ShareTile(url: shareURL, name: item.name)
            }
        }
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

extension SavedItem {
    /// The pin key when this is one of Malin's own pins, for `PinDetailView`.
    var pinKey: String? {
        if case .pin(let key) = source { key } else { nil }
    }
}

import SallyCore
import SwiftUI

extension View {
    /// DEBUG launch arguments that open a screen or seed data (see `LaunchOptions`):
    /// `-sallyPlace`, `-sallyDiscoverPlace`, `-sallyPin`, `-sallyScreen <settings|towns|saved|import>`,
    /// `-sallyImport`, `-sallyDiscoverKind`, `-sallySeedDiesel`, `-sallySeedPins` and
    /// `-sallySeedDiscoverPins`. Does nothing in release builds. Apply once, on the root view.
    func debugLaunchScreens() -> some View {
        #if DEBUG
        modifier(DebugLaunchScreens())
        #else
        self
        #endif
    }
}

#if DEBUG
private struct DebugLaunchScreens: ViewModifier {
    @Environment(UserStore.self) private var store
    @Environment(AppModel.self) private var model
    @State private var cover: Cover?
    @State private var applied = false

    /// A screen opened over the tabs, the way the app itself presents it.
    enum Cover: Identifiable {
        case place(Place)
        case pin(String)
        case settings
        case towns
        case importGoogleMaps

        var id: String {
            switch self {
            case .place(let place): "place:\(place.id)"
            case .pin(let key): "pin:\(key)"
            case .settings: "settings"
            case .towns: "towns"
            case .importGoogleMaps: "import"
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .task(id: model.dataState) {
                guard !applied, model.dataState == .ready else { return }
                applied = true
                apply(LaunchOptions.current)
            }
            .onChange(of: model.tabRequest) {
                // "See them" after an import, or planning around a town: the cover makes way.
                cover = nil
            }
            .sheet(item: $cover) { cover in
                switch cover {
                case .settings:
                    SettingsView()
                case .towns:
                    TownPicker()
                default:
                    NavigationStack {
                        screen(cover)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { self.cover = nil }
                                }
                            }
                    }
                }
            }
    }

    @ViewBuilder
    private func screen(_ cover: Cover) -> some View {
        switch cover {
        case .place(let place): PlaceDestination(place: place)
        case .pin(let key): PinDetailView(key: key)
        case .importGoogleMaps: GoogleMapsImportView()
        case .settings, .towns: EmptyView()
        }
    }

    private func apply(_ options: LaunchOptions) {
        if options.seedDiesel { DebugSeed.diesel(in: store) }
        if options.seedPins { DebugSeed.pins(in: store) }
        if DiscoverLaunch.current.seedPins { DiscoverDebugSeed.pins(in: store) }
        if let kind = DiscoverLaunch.current.kind {
            model.show(.search, route: .discover(kind))
        }
        if let id = options.placeID ?? options.discoverPlaceID, let place = model.place(id: id) {
            model.introPlayed = true
            cover = .place(place)
        } else if let key = options.pinKey {
            cover = .pin(key)
        } else if options.openImport {
            cover = .importGoogleMaps
        }
        switch options.screen {
        case .settings: cover = .settings
        case .towns: cover = .towns
        case .saved: model.show(.search, route: .saved)
        case .power, .powerSetup: break // Today pushes these itself.
        case nil: break
        }
    }
}

/// Invented records for screenshots. Never Malin's own data. Idempotent.
private enum DebugSeed {
    static func diesel(in store: UserStore) {
        let now = AppClock.now
        let day: TimeInterval = 24 * 3600
        let gull = "osm:n1447844986"       // Gull Taupō
        let bp = "osm:w1084196800"         // BP Te Heuheu Street
        if store.dieselPrices(at: gull).isEmpty {
            store.logDieselPrice(194.9, at: gull, loggedAt: now.addingTimeInterval(-23 * day))
            store.logDieselPrice(192.9, at: gull, loggedAt: now.addingTimeInterval(-9 * day))
            store.logDieselPrice(189.9, at: gull, loggedAt: now.addingTimeInterval(-2 * day - 3 * 3600))
        }
        if store.dieselPrices(at: bp).isEmpty {
            store.logDieselPrice(209.9, at: bp, loggedAt: now.addingTimeInterval(-11 * day))
        }
        if store.fillUps().isEmpty {
            store.addFillUp(litres: 58.2, totalCost: 116.34, odometerKm: 84_210, placeID: nil, date: now.addingTimeInterval(-24 * day))
            store.addFillUp(litres: 61.7, totalCost: 119.01, odometerKm: 84_720, placeID: gull, date: now.addingTimeInterval(-9 * day))
            store.addFillUp(litres: 22.0, totalCost: 46.18, placeID: bp, date: now.addingTimeInterval(-5 * day))
            store.addFillUp(litres: 55.4, totalCost: 105.21, odometerKm: 85_390, placeID: gull, date: now.addingTimeInterval(-2 * day))
        }
    }

    static func pins(in store: UserStore) {
        store.upsertPins([
            PinRecord(
                key: "debug:exact", name: "Lookout above the lake", coordinate: Coordinate(lat: -38.7009, lon: 176.0868),
                note: "Morning light. Room for a van at the top.", listNames: ["Want to go"],
                googleURL: "https://maps.google.com/?q=-38.7009,176.0868", source: .googleSavedList
            ),
            PinRecord(
                key: "debug:approx", name: "Hot pool by the river", coordinate: Coordinate(lat: -38.6420, lon: 176.1010),
                listNames: ["Want to go", "Favourite places"],
                googleURL: "https://maps.google.com/?q=hot+pool+by+the+river", source: .googleSavedList, accuracy: .approximate
            ),
        ])
    }
}
#endif

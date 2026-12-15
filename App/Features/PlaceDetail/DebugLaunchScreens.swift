import SallyCore
import SwiftUI

extension View {
    /// DEBUG launch arguments for screens and data the detail and diesel work needs:
    /// `-sallySeedDiesel`, `-sallySeedPins` and `-sallyPin <key>` (see `LaunchOptions`).
    /// Does nothing in release builds. Apply once, on the root view.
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
    @State private var pin: PinRoute?
    @State private var applied = false

    struct PinRoute: Identifiable {
        let id: String
    }

    func body(content: Content) -> some View {
        content
            .task(id: model.dataState) {
                guard !applied, model.dataState == .ready else { return }
                applied = true
                let options = LaunchOptions.current
                if options.seedDiesel { DebugSeed.diesel(in: store) }
                if options.seedPins { DebugSeed.pins(in: store) }
                if let key = options.pinKey { pin = PinRoute(id: key) }
            }
            .fullScreenCover(item: $pin) { route in
                NavigationStack {
                    PinDetailView(key: route.id)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { pin = nil }
                            }
                        }
                }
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

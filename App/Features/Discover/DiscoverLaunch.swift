import Foundation
import SallyCore

/// Discover's DEBUG launch arguments (see `LaunchOptions`), parsed into Discover's own types.
/// Release builds always get nil and false.
nonisolated struct DiscoverLaunch: Sendable {
    var placeID: String?
    var kind: PlaceKind?
    var reach: DiscoverReach?
    var walkLength: WalkLengthFilter?
    var walkGrade: WalkGradeFilter?
    var seedPins = false

    static let current: DiscoverLaunch = {
        let options = LaunchOptions.current
        return DiscoverLaunch(
            placeID: options.discoverPlaceID,
            kind: options.discoverKind.flatMap(PlaceKind.init(rawValue:)),
            reach: options.discoverReach.flatMap(DiscoverReach.init(rawValue:)),
            walkLength: options.walkLength.flatMap(WalkLengthFilter.init(rawValue:)),
            walkGrade: options.walkGrade.flatMap(WalkGradeFilter.init(rawValue:)),
            seedPins: options.seedDiscoverPins
        )
    }()

    static var reach: DiscoverReach? { current.reach }
}

#if DEBUG
/// Invented pins for screenshots of "On your lists nearby". Never Malin's own data: made-up
/// names at made-up spots near the places Discover is checked at. Idempotent.
enum DiscoverDebugSeed {
    static func pins(in store: UserStore) {
        func pin(_ key: String, _ name: String, _ lat: Double, _ lon: Double, lists: [String], approximate: Bool = true) -> PinRecord {
            PinRecord(
                key: "debug:discover-\(key)", name: name, coordinate: Coordinate(lat: lat, lon: lon),
                listNames: lists, googleURL: "https://maps.google.com/?q=\(lat),\(lon)",
                source: .googleSavedList, accuracy: approximate ? .approximate : .exact
            )
        }
        _ = store.upsertPins([
            // Taupō: a cafe, a bakery, and a pin on the Huka Falls walk itself.
            pin("taupo-cafe", "Lakefront espresso cart", -38.6889, 176.0705, lists: ["Want to go"]),
            pin("taupo-bakery", "Sourdough bakery on the hill", -38.6950, 176.0830, lists: ["Want to go"]),
            pin("taupo-huka", "Huka Falls", -38.6490, 176.0900, lists: ["Want to go"]),
            // Queenstown.
            pin("qt-burger", "Burger place by the wharf", -45.0330, 168.6600, lists: ["Want to go"]),
            pin("qt-wine", "Wine bar up the lane", -45.0315, 168.6590, lists: ["Want to go", "Favourite places"]),
            pin("qt-bakery", "Arrowtown pie shop", -44.9410, 168.8340, lists: ["Want to go"]),
            // Wellington.
            pin("wlg-coffee", "Roastery in Te Aro", -41.2950, 174.7760, lists: ["Want to go"]),
            pin("wlg-bar", "Cocktail bar on Cuba", -41.2930, 174.7750, lists: ["Favourite places"]),
            // Punakaiki and Milford Sound.
            pin("pk-cafe", "Cafe across from the rocks", -42.1130, 171.3370, lists: ["Want to go"]),
            pin("ms-cruise", "Early boat on the sound", -44.6720, 167.9260, lists: ["Want to go"], approximate: false),
        ])
    }
}
#endif

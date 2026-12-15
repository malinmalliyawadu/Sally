import Foundation
import Observation
import SallyCore
import SwiftUI

/// The maps app directions open in.
enum MapsApp: String, CaseIterable, Codable, Identifiable, Sendable {
    case apple
    case google
    case waze

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: "Apple Maps"
        case .google: "Google Maps"
        case .waze: "Waze"
        }
    }
}

/// Light, dark, or follow the system.
enum AppearancePreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Small settings, persisted in `UserDefaults`. Read and write the properties directly; each
/// write saves immediately. `-sallyAppearance` overrides `appearance` in DEBUG builds.
@Observable
final class Preferences {
    static let shared = Preferences()

    var profile: TravelProfile {
        didSet { save(profile, forKey: Keys.profile) }
    }

    var mapsApp: MapsApp {
        didSet { defaults.set(mapsApp.rawValue, forKey: Keys.mapsApp) }
    }

    var appearance: AppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    /// The colour scheme to force, if any, after debug overrides.
    var effectiveColorScheme: ColorScheme? {
        switch LaunchOptions.current.appearance {
        case "light": .light
        case "dark": .dark
        default: appearance.colorScheme
        }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let profile = "travelProfile"
        static let mapsApp = "mapsApp"
        static let appearance = "appearance"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Keys.profile),
           let stored = try? JSONDecoder().decode(TravelProfile.self, from: data) {
            profile = stored
        } else {
            profile = TravelProfile()
        }
        mapsApp = defaults.string(forKey: Keys.mapsApp).flatMap(MapsApp.init(rawValue:)) ?? .apple
        appearance = defaults.string(forKey: Keys.appearance).flatMap(AppearancePreference.init(rawValue:)) ?? .system
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}

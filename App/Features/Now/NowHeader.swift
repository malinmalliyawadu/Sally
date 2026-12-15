import SallyCore
import SwiftUI

/// "Near Taupō": where the dashboard is measuring from, with a way to plan around another
/// town and to get back to the live location.
struct NowHeader: View {
    var onChangeOrigin: () -> Void
    var onSettings: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .center, spacing: Space.xs) {
                originButton
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)
                        .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Settings")
            }
            statusRow
        }
        .signTypeLimit()
        .animation(Motion.change, value: title)
    }

    private var originButton: some View {
        Button(action: onChangeOrigin) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(title)
                    .signFont(.title)
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                    .contentTransition(.opacity)
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.inkSecondary)
            }
            .frame(minHeight: HitTarget.minimum)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityHint("Choose a town to plan around")
    }

    private var statusRow: some View {
        HStack(spacing: Space.sm) {
            Label(statusText, systemImage: statusSymbol)
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .labelStyle(.titleAndIcon)
                .fixedSize()
            if model.isPlanningAhead {
                Button("Use my location") {
                    Haptics.select()
                    model.useLiveLocation()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .frame(minHeight: HitTarget.minimum)
                .contentShape(.rect)
                .buttonStyle(.pressable)
            }
        }
        .frame(minHeight: 24)
    }

    private var title: String {
        switch model.originSource {
        case .town(let town):
            return "Around \(town.name)"
        case .live:
            if let town = model.nearestTownName {
                if let distance = model.nearestTownDistance, distance > 25_000 { return "Past \(town)" }
                return "Near \(town)"
            }
            if model.origin != nil { return "Here" }
            switch model.location.state {
            case .denied, .restricted, .unavailable: return "Where to?"
            default: return "Finding Sally"
            }
        }
    }

    private var statusText: String {
        switch model.originSource {
        case .town: return "Planning ahead"
        case .live:
            switch model.location.state {
            case .located: return model.location.isLastKnown ? "Last known location" : "Live location"
            case .denied: return "Location is off for Sally"
            case .restricted: return "Location is restricted"
            case .unavailable: return "Location unavailable"
            case .idle, .awaitingPermission, .locating: return "Getting a fix"
            }
        }
    }

    private var statusSymbol: String {
        switch model.originSource {
        case .town: return "mappin.and.ellipse"
        case .live: return model.location.isBlocked ? "location.slash.fill" : "location.fill"
        }
    }
}

/// Shown instead of the board when there is no origin yet: locating, or location off.
struct OriginNeededCard: View {
    var onChooseTown: () -> Void

    @Environment(AppModel.self) private var model
    /// A first fix usually lands within a second; only say "Finding Sally" if it does not,
    /// so launch does not flash a state that is about to vanish.
    @State private var patienceElapsed = false

    var body: some View {
        Group {
            if patienceElapsed || model.location.isBlocked || model.location.state == .unavailable {
                card
                    .transition(.opacity)
            } else {
                Color.clear.frame(height: 1)
            }
        }
        .animation(Motion.crossfade, value: patienceElapsed)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            patienceElapsed = true
        }
    }

    private var card: some View {
        Card {
            switch model.location.state {
            case .denied, .restricted, .unavailable:
                EmptyState(
                    symbol: "location.slash.fill",
                    title: "Plan around a town",
                    message: blockedMessage,
                    actionTitle: "Choose a town",
                    action: onChooseTown
                )
            case .idle, .awaitingPermission, .locating, .located:
                EmptyState(
                    symbol: "location.fill",
                    title: "Finding Sally",
                    message: "Distances appear as soon as there is a fix. You can plan around a town meanwhile.",
                    actionTitle: "Choose a town",
                    action: onChooseTown
                )
            }
        }
    }

    private var blockedMessage: String {
        switch model.location.state {
        case .denied: "Turn location on for Sally in Settings, or pick a town to measure from."
        case .restricted: "Location is restricted on this iPhone. Pick a town to measure from."
        default: "There is no fix right now. Pick a town to measure from."
        }
    }
}

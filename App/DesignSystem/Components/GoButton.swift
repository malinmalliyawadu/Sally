import SwiftUI

/// Opens directions in the Maps app. Flame means go, and only one control
/// on a screen is filled with it.
///
/// - `.filled`: full-width "Directions", for posters and detail screens.
/// - `.compact`: a 44 pt flame disc with the turn arrow, for the one card in front.
/// - `.row`: the same disc in a quiet ink, for lists, where a column of flame would shout.
///
/// ```swift
/// GoButton(placeName: place.name) { directions.open(place) }
/// GoButton(placeName: place.name, style: .compact) { ... }
/// ```
struct GoButton: View {
    enum Style {
        case filled
        case compact
        case row
    }

    let placeName: String
    var style: Style = .filled
    let action: () -> Void

    init(placeName: String, style: Style = .filled, action: @escaping () -> Void) {
        self.placeName = placeName
        self.style = style
        self.action = action
    }

    var body: some View {
        Button {
            Haptics.commit()
            action()
        } label: {
            label
        }
        .buttonStyle(PressableStyle(haptic: false))
        .accessibilityLabel("Directions to \(placeName)")
        .accessibilityHint("Opens your maps app")
    }

    @ViewBuilder
    private var label: some View {
        switch style {
        case .filled:
            HStack(spacing: Space.xs) {
                Text("Directions").lettering(.legend)
                Image(systemName: "arrow.turn.up.right").font(.body.weight(.heavy))
            }
            .foregroundStyle(Color.paper)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.flame, in: .capsule)
            .contentShape(.capsule)
        case .compact, .row:
            Image(systemName: "arrow.turn.up.right")
                .font(.body.weight(.heavy))
                .foregroundStyle(Color.paper)
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .background(style == .row ? Color.keyInkRule : Color.flame, in: .circle)
                .contentShape(.circle)
        }
    }
}

#Preview("Go buttons") {
    VStack(spacing: 20) {
        GoButton(placeName: "Snap Fitness Taupō") {}
        GoButton(placeName: "Snap Fitness Taupō", style: .compact) {}
    }
    .padding()
    .background(Color.ground)
}

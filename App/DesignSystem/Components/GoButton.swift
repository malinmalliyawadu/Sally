import SwiftUI

/// Opens directions in the Maps app. The only filled green control on any screen, because
/// green means "go here".
///
/// - `.filled`: full-width green "Directions" button, for detail screens.
/// - `.compact`: a 44 pt green disc with the turn arrow, for rows on quiet surfaces.
/// - `.onSign`: a white keyline disc with a white arrow, for rows on the green board, where a
///   green fill would vanish. It reads as the arrow on a direction sign.
///
/// ```swift
/// GoButton(placeName: place.name) { directions.open(place) }
/// GoButton(placeName: place.name, style: .onSign) { ... }
/// ```
struct GoButton: View {
    enum Style {
        case filled
        case compact
        case onSign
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
            Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.signWhite)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.signGreen, in: .rect(cornerRadius: 14, style: .continuous))
                .contentShape(.rect)
        case .compact:
            Image(systemName: "arrow.turn.up.right")
                .font(.body.weight(.bold))
                .foregroundStyle(Color.signWhite)
                .frame(width: 38, height: 38)
                .background(Color.signGreen, in: .circle)
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .contentShape(.rect)
        case .onSign:
            Image(systemName: "arrow.turn.up.right")
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(Color.signWhite)
                .frame(width: 40, height: 40)
                .overlay(Circle().strokeBorder(Color.signWhite, lineWidth: 2))
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .contentShape(.rect)
        }
    }
}

#Preview("Go buttons") {
    VStack(spacing: 20) {
        GoButton(placeName: "Snap Fitness Taupō") {}
        GoButton(placeName: "Snap Fitness Taupō", style: .compact) {}
        GoButton(placeName: "Snap Fitness Taupō", style: .onSign) {}
            .padding(12)
            .background(Color.signGreen)
    }
    .padding()
    .background(Color.surface)
}

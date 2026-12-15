import SwiftUI

/// The primary action on a quiet screen that is not "go here": an ink glass capsule with a
/// surface-coloured legend ("Choose files", "Import 1,160 places", "See them"). Flame stays
/// reserved for `GoButton`.
///
/// ```swift
/// InkButton("Choose files", systemImage: "folder") { picking = true }
/// InkButton("Import 1,160 places", isEnabled: count > 0) { session.commit() }
/// ```
struct InkButton: View {
    let title: String
    var systemImage: String?
    var isEnabled = true
    /// Full width (the default, for a screen's main action) or sized to its words (an empty
    /// state's one way forward).
    var isWide = true
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, isEnabled: Bool = true, isWide: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.isWide = isWide
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if let systemImage {
                    Image(systemName: systemImage).imageScale(.medium)
                }
                Text(title)
                    .contentTransition(.numericText())
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.ground)
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: 52)
            .glassFace(isEnabled ? .textPrimary : .ruleStrong, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.glassPress)
        .disabled(!isEnabled)
        .animation(Motion.change, value: title)
    }
}

/// A quiet action under an `InkButton` ("Done", "Choose other files"): clear glass with an
/// ink legend. Always ink: a destructive one confirms in a system dialog, which carries the red.
struct QuietTextButton: View {
    let title: String
    var role: ButtonRole?
    let action: () -> Void

    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                .glassFace(in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.glassPress)
    }
}

#Preview("Ink buttons") {
    VStack(spacing: 12) {
        InkButton("Choose files", systemImage: "folder") {}
        InkButton("Import 0 places", isEnabled: false) {}
        QuietTextButton("Done") {}
    }
    .padding()
    .background(Color.ground)
}

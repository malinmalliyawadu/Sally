import SwiftUI

/// One of a row of quiet actions under a detail header: pictogram over a short word, on the
/// raised surface ("Save", "Call", "Website", "Share"). Never flame: the only flame
/// control on a screen is `GoButton`. Pass `isOn` for a toggle such as Save; the
/// pictogram swaps with a symbol transition and the tile inverts to ink.
///
/// ```swift
/// HStack { ActionTile("Call", systemImage: "phone.fill") { ... } }
/// ActionTile(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark", isOn: saved) { ... }
/// ```
struct ActionTile: View {
    let title: String
    let systemImage: String
    var isOn = false
    let action: () -> Void

    init(_ title: String, systemImage: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ActionTileFace(title: title, systemImage: systemImage, isOn: isOn)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The look of an `ActionTile`, for controls that are not plain buttons, such as a
/// `ShareLink`, so they sit in the same row as equals.
///
/// ```swift
/// ShareLink(item: url) { ActionTileFace(title: "Share", systemImage: "square.and.arrow.up") }
///     .buttonStyle(.pressable)
/// ```
struct ActionTileFace: View {
    let title: String
    let systemImage: String
    var isOn = false
    @ScaledMetric(relativeTo: .title3) private var iconHeight: CGFloat = 24

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(height: iconHeight)
            Text(title)
                .font(.footnote.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
                .contentTransition(.opacity)
        }
        .foregroundStyle(isOn ? Color.ground : Color.textPrimary)
        .padding(.horizontal, Space.xxs)
        .padding(.vertical, Space.sm)
        .frame(maxWidth: .infinity, minHeight: 68)
        .background(isOn ? Color.textPrimary : Color.panel, in: shape)
        .overlay(shape.strokeBorder(isOn ? Color.clear : Color.rule, lineWidth: 1))
        .contentShape(shape)
        .animation(Motion.change, value: isOn)
    }
}

/// A full-width secondary action: rule capsule, ink legend, icon plus words ("Log price",
/// "Check Gaspy"). Pairs with the flame `GoButton` without competing with it.
struct SecondaryButton: View {
    let title: String
    let systemImage: String
    var trailingSymbol: String?
    let action: () -> Void

    init(_ title: String, systemImage: String, trailingSymbol: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.trailingSymbol = trailingSymbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Image(systemName: systemImage)
                    .imageScale(.medium)
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.panel, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.rule, lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
    }
}

/// A bar that offers to undo the last delete, for a few seconds: "Fill-up deleted  Undo".
/// Slides up from the bottom edge and leaves the same way.
///
/// ```swift
/// .overlay(alignment: .bottom) { UndoBar(message: undo?.message, onUndo: { ... }) }
/// ```
struct UndoBar: View {
    let message: String?
    let onUndo: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let message {
                HStack(spacing: Space.sm) {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                    Text(message)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo") {
                        Haptics.commit()
                        onUndo()
                    }
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, Space.sm)
                    .frame(minHeight: HitTarget.minimum)
                    .contentShape(.rect)
                    .buttonStyle(.pressable)
                }
                .foregroundStyle(Color.ground)
                .padding(.leading, Space.md)
                .padding(.trailing, Space.xxs)
                .background(Color.textPrimary, in: .capsule)
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.xs)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .contain)
            }
        }
        .animation(message == nil ? Motion.exit : Motion.enter, value: message)
    }
}

#Preview("Quiet buttons") {
    VStack(spacing: 16) {
        HStack(spacing: Space.xs) {
            ActionTile("Save", systemImage: "bookmark") {}
            ActionTile("Saved", systemImage: "bookmark.fill", isOn: true) {}
            ActionTile("Call", systemImage: "phone.fill") {}
            ActionTile("Copy address", systemImage: "doc.on.doc") {}
        }
        SecondaryButton("Check Gaspy", systemImage: "fuelpump", trailingSymbol: "arrow.up.right") {}
        UndoBar(message: "Fill-up deleted") {}
    }
    .padding()
    .background(Color.ground)
}

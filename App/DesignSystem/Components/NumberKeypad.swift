import SwiftUI

/// A thumb-sized number pad for one figure, such as a diesel price: 1 to 9, a decimal point,
/// 0 and delete, in sign numerals on raised keys. Edits `text` in place and refuses input
/// that would not make a valid number within the given digit limits, so the figure above it
/// never shows something unparseable.
///
/// ```swift
/// NumberKeypad(text: $entry, integerDigits: 3, fractionDigits: 1)
/// ```
struct NumberKeypad: View {
    @Binding var text: String
    var integerDigits = 3
    var fractionDigits = 1

    private let rows: [[Key]] = [
        [.digit(1), .digit(2), .digit(3)],
        [.digit(4), .digit(5), .digit(6)],
        [.digit(7), .digit(8), .digit(9)],
        [.point, .digit(0), .delete],
    ]

    enum Key: Hashable {
        case digit(Int)
        case point
        case delete
    }

    var body: some View {
        Grid(horizontalSpacing: Space.xs, verticalSpacing: Space.xs) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { key in
                        KeyButton(key: key, isEnabled: canPress(key)) { press(key) }
                    }
                }
            }
        }
    }

    private func canPress(_ key: Key) -> Bool {
        switch key {
        case .delete: return !text.isEmpty
        case .point: return fractionDigits > 0 && !text.contains(".")
        case .digit: return accepts(text + "0")
        }
    }

    private func press(_ key: Key) {
        Haptics.select()
        switch key {
        case .delete:
            if !text.isEmpty { text.removeLast() }
        case .point:
            text = text.isEmpty ? "0." : text + "."
        case .digit(let d):
            let next = (text == "0" ? "" : text) + "\(d)"
            if accepts(next) { text = next }
        }
    }

    private func accepts(_ candidate: String) -> Bool {
        let parts = candidate.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return false }
        if parts[0].count > integerDigits { return false }
        if parts.count == 2, parts[1].count > fractionDigits { return false }
        return true
    }

    private struct KeyButton: View {
        let key: Key
        let isEnabled: Bool
        let action: () -> Void

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
            Button(action: action) {
                label
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(key == .delete ? Color.clear : Color.panel, in: shape)
                    .overlay {
                        if key != .delete { shape.strokeBorder(Color.rule, lineWidth: 1) }
                    }
                    .contentShape(shape)
            }
            .buttonStyle(PressableStyle(haptic: false))
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.35)
            .accessibilityLabel(accessibilityText)
        }

        @ViewBuilder
        private var label: some View {
            switch key {
            case .digit(let d): Text("\(d)").lettering(.figure)
            case .point: Text(".").lettering(.figure)
            case .delete: Image(systemName: "delete.backward").font(.title3.weight(.semibold))
            }
        }

        private var accessibilityText: String {
            switch key {
            case .digit(let d): "\(d)"
            case .point: "Decimal point"
            case .delete: "Delete"
            }
        }
    }
}

#Preview("Keypad") {
    @Previewable @State var text = "189.9"
    VStack {
        Text(text.isEmpty ? "0" : text).lettering(.display)
        NumberKeypad(text: $text)
    }
    .padding()
    .background(Color.ground)
}

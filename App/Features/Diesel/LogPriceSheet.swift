import SallyCore
import SwiftUI

/// Log the diesel price Malin can see on a station's board: one big figure and a thumb-sized
/// keypad, then Save. Saved with the time, so the station shows "189.9c, logged 2 days ago".
///
/// The last price he logged (here, or anywhere) shows faintly as a guide until he types.
/// Unusual figures are questioned in words, not blocked; impossible ones cannot be saved.
/// Once something is typed the sheet cannot be swiped away by accident.
struct LogPriceSheet: View {
    let place: Place
    var onSaved: () -> Void = {}

    @Environment(UserStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""
    @State private var confirmDiscard = false

    var body: some View {
        let hint = (store.latestDieselPrice(at: place.id) ?? store.latestDieselPriceAnywhere()).map { DieselFormat.cents($0.centsPerLitre) }
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: Space.xs)
                VStack(spacing: Space.xxs) {
                    figure(hint: hint)
                    Text("Cents a litre on the board at \(place.name)")
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.screen)

                if let last = store.latestDieselPrice(at: place.id) {
                    Label("Last time here: \(DieselFormat.logged(last.centsPerLitre, at: last.loggedAt, now: AppClock.now))", systemImage: "clock.arrow.circlepath")
                        .labelStyle(TightLabelStyle())
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.top, Space.sm)
                }

                message
                    .frame(minHeight: 44)
                    .padding(.horizontal, Space.screen)

                Spacer(minLength: Space.sm)

                NumberKeypad(text: $entry, integerDigits: 3, fractionDigits: 1)
                    .padding(.horizontal, Space.screen)

                InkButton("Save price", isEnabled: value != nil, action: save)
                .padding(.horizontal, Space.screen)
                .padding(.top, Space.sm)
                .padding(.bottom, Space.xs)
                .accessibilityHint("Saves the price with the time now")
            }
            .background(Color.ground)
            .barTitle("Log price")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if entry.isEmpty { dismiss() } else { confirmDiscard = true }
                    }
                }
            }
            .confirmationDialog("Discard this price?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled(!entry.isEmpty)
        .presentationDetents([.large])
        .presentationBackground(Color.ground)
    }

    private func figure(hint: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
            Text(entry.isEmpty ? (hint ?? "0.0") : entry)
                .lettering(.display)
                .foregroundStyle(entry.isEmpty ? Color.ruleStrong : Color.textPrimary)
                .contentTransition(.numericText())
                .animation(Motion.numeral, value: entry)
            Text("c")
                .lettering(.heading)
                .foregroundStyle(Color.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.isEmpty ? "No price typed" : "\(entry) cents a litre")
    }

    @ViewBuilder
    private var message: some View {
        if let raw = DieselFormat.parse(entry) {
            if !DieselFormat.acceptedRange.contains(raw) {
                note("That is not a diesel price. Type cents a litre, like 189.9.", symbol: "exclamationmark.circle")
            } else if !DieselFormat.usualRange.contains(raw) {
                note("Diesel is usually between 120c and 320c. Check the number, then save if it is right.", symbol: "questionmark.circle")
            }
        }
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color.textSecondary)
            .multilineTextAlignment(.center)
            .transition(.opacity)
    }

    private var value: Double? {
        guard let raw = DieselFormat.parse(entry), DieselFormat.acceptedRange.contains(raw) else { return nil }
        return raw
    }

    private func save() {
        guard let value else { return }
        Haptics.commit()
        store.logDieselPrice(value, at: place.id)
        onSaved()
        dismiss()
    }
}

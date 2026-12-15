import SallyCore
import SwiftUI

/// The price block on a fuel station's detail screen. Sally has no live prices, so this shows
/// only what Malin logged here himself, always with its age beside it, plus the honest ways
/// to find out more: log what the board says, or check Gaspy.
struct DieselPriceCard: View {
    let place: Place
    let now: Date
    let onLogPrice: () -> Void
    let onLogFillUp: () -> Void
    /// A logged price was deleted from the history; the caller offers undo.
    let onDeletePrice: (DieselPriceSnapshot) -> Void

    @Environment(UserStore.self) private var store

    var body: some View {
        let logs = store.dieselPrices(at: place.id, limit: 6)
        Card(padding: Space.md) {
            VStack(alignment: .leading, spacing: Space.md) {
                if let latest = logs.first {
                    latestBlock(latest)
                } else {
                    emptyBlock
                }
                if logs.count > 1 {
                    history(Array(logs.dropFirst()))
                }
                buttons
            }
        }
        .animation(Motion.change, value: logs.first?.loggedAt)
    }

    private func latestBlock(_ log: DieselPriceLog) -> some View {
        let isStale = now.timeIntervalSince(log.loggedAt) > DieselFormat.staleAfter
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Your last price here")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.inkSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    price(log)
                    loggedLabel(log).fixedSize()
                }
                VStack(alignment: .leading, spacing: Space.xxs) {
                    price(log)
                    loggedLabel(log)
                }
            }
            if isStale {
                Text("Prices move every few days. Check the board or Gaspy before you fill.")
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func price(_ log: DieselPriceLog) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(DieselFormat.cents(log.centsPerLitre))
                .signFont(.distance)
                .contentTransition(.numericText(value: log.centsPerLitre))
            Text("c/L")
                .signFont(.distanceUnit)
                .foregroundStyle(Color.inkSecondary)
        }
        .foregroundStyle(Color.ink)
        .fixedSize()
    }

    private func loggedLabel(_ log: DieselPriceLog) -> some View {
        Label("Logged \(DieselFormat.age(log.loggedAt, now: now))", systemImage: "pencil")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.ink)
            .labelStyle(TightLabelStyle())
    }

    private var emptyBlock: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("No price logged here")
                .signFont(.heading)
                .foregroundStyle(Color.ink)
            Text("Sally has no live prices. Log the board price when you pass and it shows here with its age.")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func history(_ logs: [DieselPriceLog]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Earlier")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.inkSecondary)
                .padding(.bottom, Space.xxs)
            ForEach(logs) { log in
                HStack(alignment: .firstTextBaseline) {
                    Text(DieselFormat.price(log.centsPerLitre))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.ink)
                    Spacer(minLength: Space.sm)
                    Text("\(DieselFormat.day(log.loggedAt, now: now)), \(DieselFormat.age(log.loggedAt, now: now))")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                }
                .frame(minHeight: 30)
                .contentShape(.rect)
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        onDeletePrice(store.deleteDieselPrice(log))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: "Delete") { onDeletePrice(store.deleteDieselPrice(log)) }
            }
        }
    }

    /// Log price and Check Gaspy side by side while both fit whole, stacked at the largest
    /// text sizes so neither truncates.
    private var buttons: some View {
        VStack(spacing: Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.xs) { logPriceButton; gaspyButton }
                VStack(spacing: Space.xs) { logPriceButton; gaspyButton }
            }
            SecondaryButton("Log fill-up", systemImage: "plus", action: onLogFillUp)
        }
    }

    private var logPriceButton: some View {
        SecondaryButton("Log price", systemImage: "pencil", action: onLogPrice)
    }

    private var gaspyButton: some View {
        SecondaryButton("Check Gaspy", systemImage: "fuelpump", trailingSymbol: "arrow.up.right") {
            Haptics.tap()
            Gaspy.open()
        }
        .accessibilityHint("Opens the Gaspy app or website")
    }
}

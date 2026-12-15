import SallyCore
import SwiftUI

/// Malin's fill-ups, newest first, under one big figure: what he paid a litre last time. Then
/// what they add up to: the average he paid a litre and, once two fill-ups carry odometer
/// readings, litres per 100 km. Tap a fill-up to edit it,
/// swipe to delete; a delete can be undone for a few seconds.
///
/// Reached from the Diesel category list and from Settings. Push it on a `NavigationStack`.
struct DieselLogView: View {
    @Environment(UserStore.self) private var store
    @Environment(AppModel.self) private var model
    @State private var editing: FillUp?
    @State private var adding = false
    @State private var undo: Undo?

    private struct Undo: Equatable {
        let id = UUID()
        let snapshot: FillUpSnapshot
    }

    var body: some View {
        let fillUps = store.fillUps()
        let stats = FillUpStats(fillUps.map(FillUpSnapshot.init))
        let now = AppClock.now
        List {
            Section {
                DieselHero(latest: fillUps.first, stats: stats, stationName: stationName, now: now)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                SecondaryButton("Log fill-up", systemImage: "plus") { adding = true }
                    .listRowInsets(EdgeInsets(top: Space.lg, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            .listRowSeparator(.hidden)

            if !fillUps.isEmpty {
                Section {
                    ForEach(fillUps) { fillUp in
                        Button { editing = fillUp } label: {
                            FillUpRow(fillUp: fillUp, stationName: stationName(fillUp), now: now)
                        }
                        .buttonStyle(PlaceRowStyle())
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.panel)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(fillUp) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .accessibilityHint("Edit")
                    }
                } header: {
                    SectionHeader("Fill-ups", subtitle: "Newest first", count: fillUps.count)
                        .textCase(nil)
                        .padding(.horizontal, -Space.xxs)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(Space.lg)
        .scrollContentBackground(.hidden)
        .scrollEdgeBacking()
        .background(Color.ground)
        .contentMargins(.top, Space.xs, for: .scrollContent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Log fill-up")
            }
        }
        .sheet(isPresented: $adding) {
            FillUpForm(mode: .new(placeID: nil))
        }
        .sheet(item: $editing) { fillUp in
            FillUpForm(mode: .edit(fillUp)) { offerUndo($0) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            UndoBar(message: undo == nil ? nil : "Fill-up deleted") {
                if let undo { store.restoreFillUp(undo.snapshot) }
                withAnimation(Motion.change) { undo = nil }
            }
        }
        .task(id: undo?.id) {
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            undo = nil
        }
    }

    private func stationName(_ fillUp: FillUp) -> String? {
        fillUp.placeID.flatMap { model.place(id: $0)?.name }
    }

    private func delete(_ fillUp: FillUp) {
        let snapshot = withAnimation(Motion.change) { store.deleteFillUp(fillUp) }
        offerUndo(snapshot)
    }

    private func offerUndo(_ snapshot: FillUpSnapshot) {
        undo = Undo(snapshot: snapshot)
    }
}

/// The top of the log: one large, honest figure from his own fill-ups, what he paid a litre
/// last time, said plainly as his and dated, so it never reads as today's price. Under it
/// the average he has paid, the economy once two fill-ups carry odometer readings, and the
/// totals.
private struct DieselHero: View {
    let latest: FillUp?
    let stats: FillUpStats
    let stationName: (FillUp) -> String?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Diesel log")
                .lettering(.title)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let latest {
                lastPaid(latest)
                Card(padding: Space.md) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: Space.md) { figures }
                        VStack(alignment: .leading, spacing: Space.md) { figures }
                    }
                    Rectangle().fill(Color.rule).frame(height: 1).padding(.vertical, Space.sm)
                    Text(totals)
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Card {
                    EmptyState(
                        symbol: "fuelpump",
                        title: "No fill-ups yet",
                        message: "Log litres and what you paid each time you fill. Add the odometer to see how far a litre takes Sally."
                    )
                }
            }
        }
        .padding(.horizontal, Space.xxs)
    }

    private func lastPaid(_ fillUp: FillUp) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(DieselFormat.cents(fillUp.centsPerLitre))
                    .lettering(.display)
                    .contentTransition(.numericText(value: fillUp.centsPerLitre))
                Text("c/L")
                    .lettering(.heading)
                    .foregroundStyle(Color.textSecondary)
            }
            .foregroundStyle(Color.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(lastPaidLine(fillUp))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// "What you paid a litre at Gull Taupō, 2 days ago".
    private func lastPaidLine(_ fillUp: FillUp) -> String {
        let place = stationName(fillUp).map { " at \($0)" } ?? ""
        return "What you paid a litre\(place), \(DieselFormat.age(fillUp.date, now: now))"
    }

    @ViewBuilder
    private var figures: some View {
        Figure(
            value: stats.averageCentsPerLitre.map(DieselFormat.cents), unit: "c/L",
            caption: "Your average", placeholder: nil
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        Figure(
            value: stats.litresPer100Km.map { $0.formatted(.number.precision(.fractionLength(1))) }, unit: "L/100 km",
            caption: "Economy", placeholder: "Economy needs two odometer readings"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var totals: String {
        var parts = [
            "\(stats.count) \(stats.count == 1 ? "fill-up" : "fill-ups")", DieselFormat.litres(stats.totalLitres),
            DieselFormat.dollars(stats.totalCost),
        ]
        if let km = stats.kilometres { parts.append("\(km.formatted()) km measured") }
        return parts.joined(separator: ", ")
    }

    /// A figure with its caption under it.
    private struct Figure: View {
        let value: String?
        let unit: String
        let caption: String
        let placeholder: String?

        var body: some View {
            VStack(alignment: .leading, spacing: Space.xxs) {
                if let value {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(value)
                            .lettering(.distance)
                            .contentTransition(.numericText())
                        Text(unit)
                            .lettering(.distanceUnit)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(caption)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                } else if let placeholder {
                    Text(placeholder)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// One fill-up: when and where, the amounts, and what it cost a litre on the right.
private struct FillUpRow: View {
    let fillUp: FillUp
    let stationName: String?
    let now: Date

    var body: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            ServiceTile(symbol: "fuelpump.fill", size: .sm)
            VStack(alignment: .leading, spacing: 3) {
                Text(stationName ?? "Fill-up")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: Space.hair) {
                Text(DieselFormat.cents(fillUp.centsPerLitre))
                    .lettering(.rowDistance)
                Text("c/L")
                    .lettering(.rowDistanceUnit)
                    .foregroundStyle(Color.textSecondary)
            }
            .foregroundStyle(Color.textPrimary)
            .fixedSize()
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .frame(minHeight: HitTarget.minimum)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        var parts = [DieselFormat.day(fillUp.date, now: now), DieselFormat.litres(fillUp.litres), DieselFormat.dollars(fillUp.totalCost)]
        if let km = fillUp.odometerKm { parts.append(DieselFormat.odometer(km)) }
        return parts.joined(separator: ", ")
    }
}

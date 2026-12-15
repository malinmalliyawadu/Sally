import SallyCore
import SwiftUI

/// Malin's fill-ups, newest first, with what they add up to: the average he paid a litre and,
/// once two fill-ups carry odometer readings, litres per 100 km. Tap a fill-up to edit it,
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
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Diesel log")
                        .signFont(.title)
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("What you paid and how far it went")
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                }
                .padding(.bottom, Space.sm)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                StatsPanel(stats: stats)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                SecondaryButton("Log fill-up", systemImage: "plus") { adding = true }
                    .listRowInsets(EdgeInsets(top: Space.sm, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            .listRowSeparator(.hidden)

            if fillUps.isEmpty {
                Section {
                    EmptyState(
                        symbol: "fuelpump",
                        title: "No fill-ups yet",
                        message: "Log litres and what you paid each time you fill. Add the odometer to see how far a litre takes Sally."
                    )
                    .listRowBackground(Color.surfaceRaised)
                }
            } else {
                Section {
                    ForEach(fillUps) { fillUp in
                        Button { editing = fillUp } label: {
                            FillUpRow(fillUp: fillUp, stationName: fillUp.placeID.flatMap { model.place(id: $0)?.name }, now: now)
                        }
                        .buttonStyle(PlaceRowStyle())
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.surfaceRaised)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(fillUp) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .accessibilityHint("Edit")
                    }
                } header: {
                    Text("Fill-ups, newest first")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(Space.lg)
        .scrollContentBackground(.hidden)
        .scrollEdgeBacking()
        .background(Color.surface)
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

    private func delete(_ fillUp: FillUp) {
        let snapshot = withAnimation(Motion.change) { store.deleteFillUp(fillUp) }
        offerUndo(snapshot)
    }

    private func offerUndo(_ snapshot: FillUpSnapshot) {
        undo = Undo(snapshot: snapshot)
    }
}

/// The two figures that matter, set like a sign: average price paid and economy.
private struct StatsPanel: View {
    let stats: FillUpStats

    var body: some View {
        Card(padding: Space.md) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Space.md) { figures }
                VStack(alignment: .leading, spacing: Space.md) { figures }
            }
            if stats.count > 0 {
                RoadLine()
                    .padding(.vertical, Space.sm)
                Text(totals)
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private var figures: some View {
        Figure(
            caption: "Average paid",
            value: stats.averageCentsPerLitre.map(DieselFormat.cents),
            unit: "c/L",
            placeholder: "Log a fill-up"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        Figure(
            caption: "Economy",
            value: stats.litresPer100Km.map { $0.formatted(.number.precision(.fractionLength(1))) },
            unit: "L/100 km",
            placeholder: "Needs two odometer readings"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var totals: String {
        var parts = ["\(stats.count) \(stats.count == 1 ? "fill-up" : "fill-ups")", DieselFormat.litres(stats.totalLitres), DieselFormat.dollars(stats.totalCost)]
        if let km = stats.kilometres { parts.append("\(km.formatted()) km measured") }
        return parts.joined(separator: ", ")
    }

    private struct Figure: View {
        let caption: String
        let value: String?
        let unit: String
        let placeholder: String

        var body: some View {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(caption)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.inkSecondary)
                if let value {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(value)
                            .signFont(.distance)
                            .contentTransition(.numericText())
                        Text(unit)
                            .signFont(.distanceUnit)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                } else {
                    Text(placeholder)
                        .font(.subheadline)
                        .foregroundStyle(Color.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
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
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: Space.hair) {
                Text(DieselFormat.cents(fillUp.centsPerLitre))
                    .signFont(.rowDistance)
                Text("c/L")
                    .signFont(.rowDistanceUnit)
                    .foregroundStyle(Color.inkSecondary)
            }
            .foregroundStyle(Color.ink)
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

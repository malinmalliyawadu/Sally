import SallyCore
import SwiftUI

/// Add or edit a fill-up: litres, total paid, an optional odometer reading, the station and
/// when. The price per litre works itself out as Malin types.
///
/// Numbers use the decimal and number pads. Problems are explained under the field they
/// belong to; only a missing or impossible figure stops the save. Once anything changes the
/// sheet cannot be swiped away, and Cancel asks before throwing the entry away.
struct FillUpForm: View {
    enum Mode {
        /// A new fill-up, optionally at a station (prefilled when started from its detail).
        case new(placeID: String?)
        case edit(FillUp)
    }

    let mode: Mode
    /// Called after a delete from the edit form, with what was deleted, so the caller can
    /// offer undo.
    var onDelete: ((FillUpSnapshot) -> Void)?

    @Environment(UserStore.self) private var store
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    @State private var litres = ""
    @State private var total = ""
    @State private var odometer = ""
    @State private var placeID: String?
    @State private var date = AppClock.now
    @State private var original: Draft?
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    @State private var showProblems = false

    private enum Field: Hashable { case litres, total, odometer }

    /// The form's values as typed, to tell whether anything changed.
    private struct Draft: Equatable {
        var litres: String
        var total: String
        var odometer: String
        var placeID: String?
        var date: Date
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    summary
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }

                Section {
                    numberRow("Litres", text: $litres, field: .litres, unit: "L", keyboard: .decimalPad, prompt: "62.4")
                    numberRow("Total paid", text: $total, field: .total, unit: nil, prefix: "$", keyboard: .decimalPad, prompt: "121.62")
                } footer: {
                    problemText(amountProblem)
                }
                .listRowBackground(Color.surfaceRaised)

                Section {
                    numberRow("Odometer", text: $odometer, field: .odometer, unit: "km", keyboard: .numberPad, prompt: "Optional")
                } footer: {
                    if let problem = odometerProblem {
                        problemText(problem)
                    } else {
                        Text("Two or more readings give you litres per 100 km.")
                    }
                }
                .listRowBackground(Color.surfaceRaised)

                Section {
                    Picker("Station", selection: $placeID) {
                        Text("Not set").tag(String?.none)
                        ForEach(stationChoices, id: \.id) { place in
                            Text(place.name).tag(Optional(place.id))
                        }
                    }
                    DatePicker("When", selection: $date, in: ...AppClock.now.addingTimeInterval(3600))
                }
                .listRowBackground(Color.surfaceRaised)

                if case .edit = mode {
                    Section {
                        Button("Delete fill-up", role: .destructive) { confirmDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Color.surfaceRaised)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeBacking()
            .background(Color.surface)
            .navigationTitle(isEditing ? "Edit fill-up" : "Log fill-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if isDirty { confirmDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(focus == .odometer ? "Done" : "Next") { advanceFocus() }
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog("Discard this fill-up?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .confirmationDialog("Delete this fill-up?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You can undo straight after.")
            }
        }
        .interactiveDismissDisabled(isDirty)
        .presentationBackground(Color.surface)
        .onAppear(perform: load)
    }

    // MARK: Pieces

    /// The figure that matters, worked out live: what this fill-up cost a litre.
    private var summary: some View {
        VStack(spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(perLitre.map(DieselFormat.cents) ?? "0.0")
                    .signFont(.display)
                    .foregroundStyle(perLitre == nil ? Color.inkFaint : Color.ink)
                    .contentTransition(.numericText())
                    .animation(Motion.numeral, value: perLitre)
                Text("c a litre")
                    .signFont(.label)
                    .foregroundStyle(Color.inkSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(perLitre == nil ? "Type litres and the total to see the price" : "Worked out from what you paid")
                .font(.footnote)
                .foregroundStyle(Color.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }

    private func numberRow(
        _ title: String, text: Binding<String>, field: Field, unit: String?, prefix: String? = nil,
        keyboard: UIKeyboardType, prompt: String
    ) -> some View {
        HStack(spacing: Space.xs) {
            Text(title)
                .foregroundStyle(Color.ink)
            Spacer(minLength: Space.sm)
            if let prefix {
                Text(prefix).foregroundStyle(Color.inkSecondary)
            }
            TextField(title, text: text, prompt: Text(prompt).foregroundStyle(Color.inkFaint))
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .focused($focus, equals: field)
                .font(.body.monospacedDigit())
                // Hug the figure so a "$" prefix sits against it, not mid-row.
                .fixedSize(horizontal: true, vertical: false)
            // Every row keeps the unit column, so figures line up down the form.
            Text(unit ?? "")
                .foregroundStyle(Color.inkSecondary)
                .frame(minWidth: 24, alignment: .leading)
                .accessibilityHidden(unit == nil)
        }
        .contentShape(.rect)
        .onTapGesture { focus = field }
        .frame(minHeight: HitTarget.minimum)
    }

    @ViewBuilder
    private func problemText(_ problem: String?) -> some View {
        if let problem {
            Label(problem, systemImage: "exclamationmark.circle")
                .foregroundStyle(Color.ink)
        }
    }

    // MARK: Values

    private var isEditing: Bool {
        if case .edit = mode { true } else { false }
    }

    private var draft: Draft {
        Draft(litres: litres, total: total, odometer: odometer, placeID: placeID, date: date)
    }

    private var isDirty: Bool { original.map { $0 != draft } ?? false }

    private var litresValue: Double? { DieselFormat.parse(litres) }
    private var totalValue: Double? { DieselFormat.parse(total.replacingOccurrences(of: "$", with: "")) }
    private var odometerValue: Int? { Int(odometer.filter(\.isNumber)) }

    private var perLitre: Double? {
        guard let l = litresValue, let t = totalValue, l > 0, t > 0 else { return nil }
        return t / l * 100
    }

    /// What is wrong with litres and total, in words. Missing values only count once Save
    /// has been tried, so an empty form does not shout.
    private var amountProblem: String? {
        if litresValue == nil || totalValue == nil {
            return showProblems ? "Add the litres and the total paid." : nil
        }
        guard let l = litresValue, let t = totalValue else { return nil }
        if l <= 0 || l > 400 { return "Litres should be between 1 and 400." }
        if t <= 0 || t > 2_000 { return "The total should be between $1 and $2,000." }
        if let c = perLitre, !DieselFormat.usualRange.contains(c) {
            return "That is \(DieselFormat.price(c)) a litre, which is unusual. Check the litres and the total."
        }
        return nil
    }

    private var odometerProblem: String? {
        guard let km = odometerValue else { return nil }
        let earlier = store.fillUps()
            .filter { $0.date < date && $0.odometerKm != nil && !isSame($0) }
            .max { $0.date < $1.date }
        if let earlier, let previous = earlier.odometerKm, km <= previous {
            return "Lower than the \(DieselFormat.odometer(previous)) logged on \(DieselFormat.day(earlier.date, now: AppClock.now))."
        }
        return nil
    }

    private func isSame(_ fillUp: FillUp) -> Bool {
        if case .edit(let editing) = mode { return editing.persistentModelID == fillUp.persistentModelID }
        return false
    }

    /// Nearby diesel stations, plus the current one if it is further away.
    private var stationChoices: [Place] {
        var places = model.answers(for: .diesel).prefix(12).map(\.place)
        if let placeID, !places.contains(where: { $0.id == placeID }), let place = model.place(id: placeID) {
            places.insert(place, at: 0)
        }
        return places
    }

    /// Hard limits: only these stop a save.
    private var isSavable: Bool {
        guard let l = litresValue, let t = totalValue else { return false }
        return l > 0 && l <= 400 && t > 0 && t <= 2_000
    }

    // MARK: Actions

    private func load() {
        guard original == nil else { return }
        switch mode {
        case .new(let id):
            placeID = id
        case .edit(let fillUp):
            litres = Self.text(fillUp.litres)
            total = fillUp.totalCost.formatted(.number.precision(.fractionLength(2)).grouping(.never))
            odometer = fillUp.odometerKm.map(String.init) ?? ""
            placeID = fillUp.placeID
            date = fillUp.date
        }
        original = draft
        if case .new = mode { focus = .litres }
    }

    private static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    private func advanceFocus() {
        switch focus {
        case .litres: focus = .total
        case .total: focus = .odometer
        default: focus = nil
        }
    }

    private func save() {
        guard isSavable, let l = litresValue, let t = totalValue else {
            withAnimation(Motion.change) { showProblems = true }
            Haptics.select()
            return
        }
        let values = FillUpSnapshot(date: date, litres: l, totalCost: t, odometerKm: odometerValue, placeID: placeID)
        switch mode {
        case .new:
            store.addFillUp(litres: l, totalCost: t, odometerKm: values.odometerKm, placeID: placeID, date: date)
        case .edit(let fillUp):
            store.updateFillUp(fillUp, with: values)
        }
        Haptics.commit()
        dismiss()
    }

    private func delete() {
        guard case .edit(let fillUp) = mode else { return }
        let snapshot = store.deleteFillUp(fillUp)
        onDelete?(snapshot)
        dismiss()
    }
}

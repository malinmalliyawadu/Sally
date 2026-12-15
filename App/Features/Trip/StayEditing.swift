import SallyCore
import SwiftUI

/// His note on a stay: what it was like, who he met, whether to come back.
struct StayNoteSheet: View {
    let stay: TripLog.Stay

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    init(stay: TripLog.Stay) {
        self.stay = stay
        _text = State(initialValue: stay.note ?? "")
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.body)
                .foregroundStyle(Color.textPrimary)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, Space.md)
                .focused($focused)
                .background(Color.ground)
                .navigationTitle(stay.name.isEmpty ? "Note" : stay.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.ground, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Haptics.commit()
                            TripLog.shared.setNote(text, for: stay.id)
                            dismiss()
                        }
                    }
                }
                .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Puts a stay at the right camp: the camps close to where she stood, nearest first, or back
/// to the one Sally matched herself.
struct StayPlacePicker: View {
    let stay: TripLog.Stay

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    Text("The camps within 5 km of where Sally stood that night.")
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, Space.xxs)
                    let camps = model.catalog.nearest([.camp], to: stay.coordinate, limit: 20, within: 5_000)
                    if camps.isEmpty {
                        Text("No camps in the data that close.")
                            .font(.body)
                            .foregroundStyle(Color.textPrimary)
                    } else {
                        Card {
                            ForEach(Array(camps.enumerated()), id: \.element.id) { index, hit in
                                if index > 0 { CardDivider() }
                                PlaceRow(place: hit.place, meters: hit.distanceMeters, detail: hit.id == stay.placeID ? "this one now" : nil) {
                                    Haptics.commit()
                                    TripLog.shared.setPlace(hit.id, for: stay.id)
                                    dismiss()
                                }
                            }
                        }
                    }
                    if stay.placeIsUserSet {
                        QuietTextButton("Let Sally match it") {
                            Haptics.commit()
                            TripLog.shared.setPlace(nil, for: stay.id)
                            dismiss()
                        }
                    }
                }
                .padding(Space.screen)
            }
            .background(Color.ground)
            .scrollEdgeBacking()
            .navigationTitle("Which camp?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// Adds nights Sally missed: when, how many, and where, from the camps and towns in the data.
struct AddStaySheet: View {
    let onAdd: (String) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var firstNight = Calendar.newZealand.date(byAdding: .day, value: -1, to: AppClock.now) ?? AppClock.now
    @State private var nights = 1
    @State private var query = ""
    @State private var results: [Choice] = []

    /// Somewhere a stay can be.
    struct Choice: Identifiable, Hashable {
        let id: String
        let name: String
        let detail: String
        let coordinate: Coordinate
        let placeID: String?
        let symbol: String
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("First night", selection: $firstNight, in: ...AppClock.now, displayedComponents: .date)
                    Stepper(value: $nights, in: 1...60) {
                        Text(TripText.nightsWord(nights))
                            .monospacedDigit()
                    }
                }
                .listRowBackground(Color.panel)
                Section {
                    ForEach(results) { choice in
                        Button {
                            add(choice)
                        } label: {
                            HStack(spacing: Space.sm) {
                                Image(systemName: choice.symbol)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.textSecondary)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(choice.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.textPrimary)
                                    Text(choice.detail)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .accessibilityHint("Adds the stay here")
                    }
                } header: {
                    Text(query.isEmpty ? "Camps near you" : "Where")
                } footer: {
                    Text("Search for the camp or the nearest town. A night you add wins over anything Sally noted for it.")
                }
                .listRowBackground(Color.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Color.ground)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Camp or town")
            .navigationTitle("Add a night")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task(id: query) { await search() }
        }
    }

    private func add(_ choice: Choice) {
        Haptics.commit()
        let day = TripDay(containing: firstNight, calendar: .newZealand)
        let id = TripLog.shared.addStay(firstNight: day, nights: nights, coordinate: choice.coordinate, placeID: choice.placeID)
        dismiss()
        onAdd(id)
    }

    private func search() async {
        let origin = model.origin
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            guard let origin else { results = []; return }
            results = model.catalog.nearest([.camp], to: origin, limit: 12, within: 50_000).map { camp($0.place, meters: $0.distanceMeters) }
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        await PlaceSearch.shared.prepare(catalog: model.catalog, gazetteer: model.gazetteer)
        guard let index = PlaceSearch.shared.index, !Task.isCancelled else { return }
        let found = await index.search(trimmed, from: origin, pins: [], placeLimit: 60, townLimit: 5)
        guard !Task.isCancelled else { return }
        let camps = found.places.filter { $0.place.kind == .camp }.prefix(15).map { camp($0.place, meters: origin == nil ? nil : $0.distanceMeters) }
        let towns = found.towns.map { town in
            Choice(id: "town:" + town.id, name: "Near \(town.name)", detail: town.region ?? "Town",
                   coordinate: Coordinate(lat: town.lat, lon: town.lon), placeID: nil, symbol: "building.2")
        }
        results = found.townsLead ? towns + camps : camps + towns
    }

    private func camp(_ place: Place, meters: Double?) -> Choice {
        let where_ = place.locality ?? place.region
        let detail = [meters.map(Format.distance), where_].compactMap { $0 }.joined(separator: ", ")
        return Choice(id: place.id, name: place.name, detail: detail.isEmpty ? "Camp" : detail,
                      coordinate: place.coordinate, placeID: place.id, symbol: "tent")
    }
}

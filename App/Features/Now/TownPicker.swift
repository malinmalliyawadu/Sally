import SallyCore
import SwiftUI

/// Pick a town to plan around, or go back to the live location. Works offline: towns are
/// bundled.
struct TownPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if model.isPlanningAhead || model.location.state == .located {
                    Section {
                        Button {
                            Haptics.select()
                            model.useLiveLocation()
                            dismiss()
                        } label: {
                            Label("Use my location", systemImage: "location.fill")
                                .foregroundStyle(Color.ink)
                        }
                        .listRowBackground(Color.surfaceRaised)
                    }
                }
                Section(query.isEmpty ? "Towns" : "Matches") {
                    ForEach(results) { town in
                        Button {
                            Haptics.select()
                            model.planAround(town)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(town.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.ink)
                                if let region = town.region, region != town.name {
                                    Text(region)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.inkSecondary)
                                }
                            }
                            .frame(minHeight: HitTarget.minimum)
                        }
                        .listRowBackground(Color.surfaceRaised)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeBacking()
            .background(Color.surface)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Town or city")
            .navigationTitle("Plan around")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private var results: [Town] {
        if !query.isEmpty { return model.gazetteer.search(query, limit: 40) }
        // Without a query, the bigger places first.
        return model.gazetteer.towns
            .filter { $0.rank == "city" || $0.rank == "town" }
            .sorted { ($0.population ?? 0) > ($1.population ?? 0) }
            .prefix(60)
            .map { $0 }
    }
}

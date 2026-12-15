import SallyCore
import SwiftUI

/// Memberships, preferences and attribution. Reached from the gear on Now.
struct SettingsView: View {
    /// Where to open, for example straight into the Google Maps import.
    var startAt: SettingsRoute?

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @State private var path: [SettingsRoute] = []

    var body: some View {
        @Bindable var preferences = preferences
        NavigationStack(path: $path) {
            Form {
                SavedPlacesSettingsSection()

                Section {
                    Toggle("Snap Fitness", isOn: profileBinding(\.snapMember))
                    Toggle("CityFitness", isOn: profileBinding(\.cityFitnessMember))
                    Toggle("CityFitness Simplicity", isOn: profileBinding(\.simplicityAccess))
                    Toggle("NZMCA", isOn: profileBinding(\.nzmcaMember))
                } header: {
                    Text("Memberships")
                } footer: {
                    Text("Shower shows only gyms you can get into. NZMCA parks appear for members.")
                }
                .listRowBackground(Color.surfaceRaised)

                Section {
                    Toggle("Certified self-contained", isOn: profileBinding(\.selfContained))
                    NavigationLink(value: SettingsRoute.dieselLog) {
                        Text("Diesel log")
                            .foregroundStyle(Color.ink)
                    }
                } header: {
                    Text("Van")
                } footer: {
                    Text("Some camps are for certified self-contained vehicles only. The diesel log keeps your fill-ups and economy.")
                }
                .listRowBackground(Color.surfaceRaised)

                Section {
                    Toggle("Free camping first", isOn: profileBinding(\.preferFreeCamps))
                } header: {
                    Text("Sleep")
                } footer: {
                    Text("Free sites come ahead of paid ones unless they are much further away. Turn off to see camps strictly nearest first.")
                }
                .listRowBackground(Color.surfaceRaised)

                Section("Directions") {
                    Picker("Open directions in", selection: $preferences.mapsApp) {
                        ForEach(MapsApp.allCases) { app in
                            Text(app.title).tag(app)
                        }
                    }
                }
                .listRowBackground(Color.surfaceRaised)

                Section("Appearance") {
                    Picker("Appearance", selection: $preferences.appearance) {
                        ForEach(AppearancePreference.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.surfaceRaised)

                Section {
                    Text("Place data from OpenStreetMap contributors (ODbL), the Department of Conservation (CC BY 4.0) and New Zealand councils (CC BY 4.0). Gym locations from Snap Fitness and CityFitness.")
                        .font(.footnote)
                        .foregroundStyle(Color.inkSecondary)
                    if !model.catalog.generated.isEmpty {
                        LabeledContent("Data updated", value: model.catalog.generated)
                    }
                    LabeledContent("Places", value: model.catalog.places.count.formatted())
                } header: {
                    Text("About")
                }
                .listRowBackground(Color.surfaceRaised)
            }
            .scrollContentBackground(.hidden)
            .scrollEdgeBacking()
            .background(Color.surface)
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .importGoogleMaps: GoogleMapsImportView()
                case .dieselLog: DieselLogView()
                }
            }
            .onAppear {
                if let startAt, path.isEmpty { path = [startAt] }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func profileBinding(_ keyPath: WritableKeyPath<TravelProfile, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.profile[keyPath: keyPath] },
            set: { model.profile[keyPath: keyPath] = $0 }
        )
    }
}

/// Screens pushed inside Settings.
enum SettingsRoute: Hashable {
    /// Google Takeout import. `GoogleMapsImportView` is the hook the import screen replaces.
    case importGoogleMaps
    /// Fill-ups and economy (`DieselLogView`), also reached from the Diesel list.
    case dieselLog
}

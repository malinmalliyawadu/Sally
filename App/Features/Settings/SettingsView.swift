import SallyCore
import SwiftUI

/// Settings, opened from Today in a sheet: his places, memberships, the van, how lists are
/// ordered, directions, appearance, the trip log, and what Sally is built from and owes.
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
                SettingsMasthead()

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
                .tint(Color.bush)
                .listRowBackground(Color.panel)

                Section {
                    Toggle("Certified self-contained", isOn: profileBinding(\.selfContained))
                    NavigationLink(value: SettingsRoute.dieselLog) {
                        Text("Diesel log")
                    }
                    NavigationLink(value: SettingsRoute.power) {
                        Text("Power")
                    }
                } header: {
                    Text("Van")
                } footer: {
                    Text("Some camps are for certified self-contained vehicles only. The diesel log keeps your fill-ups and economy. Power hears the solar controller and the River.")
                }
                .tint(Color.bush)
                .listRowBackground(Color.panel)

                Section {
                    Toggle("Free camping first", isOn: profileBinding(\.preferFreeCamps))
                } header: {
                    Text("Sleep")
                } footer: {
                    Text("Free sites come ahead of paid ones unless they are much further away. Turn off to see camps strictly nearest first.")
                }
                .tint(Color.bush)
                .listRowBackground(Color.panel)

                Section("Directions") {
                    Picker("Open directions in", selection: $preferences.mapsApp) {
                        ForEach(MapsApp.allCases) { app in
                            Text(app.title).tag(app)
                        }
                    }
                }
                .listRowBackground(Color.panel)

                Section("Appearance") {
                    Picker("Appearance", selection: $preferences.appearance) {
                        ForEach(AppearancePreference.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Appearance")
                }
                .listRowBackground(Color.panel)

                TripLogSettings()

                AboutSection()
            }
            .foregroundStyle(Color.textPrimary)
            .scrollContentBackground(.hidden)
            .softScrollEdges()
            .background(Color.ground)
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .importGoogleMaps: GoogleMapsImportView()
                case .dieselLog: DieselLogView()
                case .power: PowerSetupView()
                case .photoCredits: PhotoCreditsView()
                }
            }
            .onAppear {
                if let startAt, path.isEmpty { path = [startAt] }
            }
            .onChange(of: model.tabRequest) {
                // "See them" after an import, or another tab asked for: make way.
                dismiss()
            }
            .barTitle("Settings")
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
    /// The Google Takeout import.
    case importGoogleMaps
    /// Fill-ups and economy (`DieselLogView`), also reached from the Diesel list.
    case dieselLog
    /// Every photographer whose picture Sally carries.
    case photoCredits
    /// The solar controller, the River and the panels (`PowerSetupView`).
    case power
}

/// Sally herself at the top of Settings, on the ground with no panel around her.
private struct SettingsMasthead: View {
    var body: some View {
        Section {
            VStack(spacing: Space.xs) {
                SprinterMark(width: 168)
                Text("Sally")
                    .lettering(.title)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.xs)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

/// What the data is, when it was built, and everyone Sally owes credit to.
private struct AboutSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            LabeledContent("Places", value: model.catalog.places.count.formatted())
            if !model.catalog.generated.isEmpty {
                LabeledContent("Data updated", value: model.catalog.generated)
            }
            ForEach(Attribution.all) { source in
                AttributionRow(source: source)
            }
            NavigationLink(value: SettingsRoute.photoCredits) {
                LabeledContent("Photo credits", value: PhotoCreditsView.imageCount.formatted())
            }
        } header: {
            Text("About")
        } footer: {
            Text("Every place, the land and the photos are on this iPhone, so Sally works without signal.")
        }
        .listRowBackground(Color.panel)
    }
}

/// One source Sally is built from: who, what they gave, the licence, and where to read it.
private struct AttributionRow: View {
    let source: Attribution

    var body: some View {
        Link(destination: source.url) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                        .font(.body)
                        .foregroundStyle(Color.textPrimary)
                    Text("\(source.gave), \(source.licence)")
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityHint("Opens their licence page")
    }
}

/// The credit Sally owes for its data, in the words of each licence.
struct Attribution: Identifiable {
    let name: String
    let gave: String
    let licence: String
    let url: URL
    var id: String { name }

    static let all: [Attribution] = [
        Attribution(
            name: "OpenStreetMap contributors",
            gave: "Places, coast, lakes, rivers, roads and peaks",
            licence: "ODbL",
            url: URL(string: "https://www.openstreetmap.org/copyright")!
        ),
        Attribution(
            name: "Department of Conservation",
            gave: "Campsites and tracks",
            licence: "CC BY 4.0",
            url: URL(string: "https://www.doc.govt.nz/about-us/our-policies-and-profile/copyright/")!
        ),
        Attribution(
            name: "New Zealand councils",
            gave: "Freedom camping areas",
            licence: "CC BY 4.0",
            url: URL(string: "https://creativecommons.org/licenses/by/4.0/")!
        ),
        Attribution(
            name: "Terrain Tiles on AWS Open Data",
            gave: "The shape of the land, from Mapzen, LINZ, SRTM and others",
            licence: "see their sources",
            url: URL(string: "https://github.com/tilezen/joerd/blob/master/docs/attribution.md")!
        ),
        Attribution(
            name: "Snap Fitness and CityFitness",
            gave: "Gym locations and hours",
            licence: "from their websites",
            url: URL(string: "https://www.snapfitness.com/nz/gyms/")!
        ),
    ]
}

import SallyCore
import SwiftUI

/// Pins Sally searched Apple Maps for and found nothing it was sure of. Each stays in Saved
/// as it is (approximate, or not placed); here Malin can open it in Google Maps, search
/// again with other words, or leave it be.
struct PlacesToCheckView: View {
    @Environment(UserStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var editing: SavedItem?
    @State private var query = ""
    private var refiner: PinRefiner { .shared }

    var body: some View {
        let items = refiner.pinsToCheck()
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                Text("Sally searched Apple Maps for these and found nothing it was sure was the same place. They stay in Saved; an approximate one keeps its rough distance, and Go opens it in Google Maps.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if items.isEmpty {
                    Card {
                        EmptyState(symbol: "checkmark.circle", title: "Nothing to check", message: "Every place Sally looked for is pinpointed or left as it is.")
                    }
                } else {
                    Card {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { CardDivider() }
                                row(item)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .background(Color.surface)
        .navigationTitle("Places to check")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !items.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Leave all") { refiner.skipAll() }
                        .accessibilityHint("Keeps every place as it is and clears this list")
                }
            }
        }
        .alert("Search again", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { item in
            TextField("Name and town", text: $query)
            Button("Search") { refiner.retry(item.pinKeyValue, query: query) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Try the name as it appears on Apple Maps, with the town.")
        }
    }

    private func row(_ item: SavedItem) -> some View {
        HStack(alignment: .center, spacing: Space.sm) {
            PlaceTile(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.coordinate == nil ? "Not placed" : "Approximate position, from the Google link")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Menu {
                if let url = item.googleURL.flatMap(URL.init(string:)) {
                    Button("Open in Google Maps", systemImage: "arrow.up.right.square") { openURL(url) }
                }
                Button("Search again", systemImage: "magnifyingglass") {
                    query = store.pin(key: item.pinKeyValue)?.refineQuery ?? item.name
                    editing = item
                }
                Button("Leave it as it is", systemImage: "checkmark") { refiner.skip(item.pinKeyValue) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Color.ink)
                    .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Options for \(item.name)")
        }
        .padding(.leading, Space.md)
        .padding(.trailing, Space.xxs)
        .padding(.vertical, Space.xs)
    }
}

/// Settings > Saved places: the import, what came in, and the background pinpointing.
struct SavedPlacesSettingsSection: View {
    @Environment(UserStore.self) private var store
    private var refiner: PinRefiner { .shared }

    var body: some View {
        let imported = store.importedPinCount()
        Section {
            NavigationLink(value: SettingsRoute.importGoogleMaps) {
                Label("Import from Google Maps", systemImage: "square.and.arrow.down")
                    .foregroundStyle(Color.ink)
            }
            if imported > 0 {
                NavigationLink {
                    ImportedPlacesView()
                } label: {
                    LabeledContent {
                        Text(imported.formatted())
                    } label: {
                        Label("Imported places", systemImage: "bookmark")
                            .foregroundStyle(Color.ink)
                    }
                }
            }
            if refiner.status.unmatched > 0 {
                NavigationLink {
                    PlacesToCheckView()
                } label: {
                    LabeledContent {
                        Text(refiner.status.unmatched.formatted())
                    } label: {
                        Label("Places to check", systemImage: "scope")
                            .foregroundStyle(Color.ink)
                    }
                }
            }
        } header: {
            Text("Saved places")
        } footer: {
            if imported > 0 {
                RefinerStatusLine()
            } else {
                Text("Bring in your Google Maps lists from a Google Takeout export.")
            }
        }
        .listRowBackground(Color.surfaceRaised)
    }
}

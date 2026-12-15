import SallyCore
import SwiftUI

/// Your places, pushed in Search: dataset places Malin saved plus his own pins (Google Maps
/// imports and shares), as one collection, nearest first from wherever Sally is measuring.
///
/// His lists run to well over a thousand pins worldwide, so:
/// - the list always has a cut-off ("Within 50 km", "All of New Zealand", "Everywhere"),
///   and an empty cut-off says how many are further and which is nearest;
/// - ranking runs off the main thread on a value snapshot (`SavedListing.make`), the rows
///   are a `List` (lazy and swipeable), and nothing is worked out per frame;
/// - the nearest three stand on an ink panel, the rest follow in distance bands.
///
/// Removing a place (swipe or long press) can be undone for a few seconds. After an import,
/// "See them" lands here and the arrival plays once (`SavedArrivalMotion`).
struct SavedView: View {
    let zoom: Namespace.ID
    let open: (SearchRoute) -> Void

    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scope: SavedScope = .nearby
    @State private var list: String?
    @State private var query = ""
    @State private var listing: SavedListing?
    @State private var undo: SavedUndo?
    @State private var undoTask: Task<Void, Never>?
    @State private var arrival = Arrival()
    @State private var arrivalTask: Task<Void, Never>?

    /// How many of the nearest stand on the panel.
    static let leadCount = 3

    var body: some View {
        List {
            ScreenTitle("Your places")
                .padding(.top, Space.xs)
                .savedRow()
            if let listing {
                SavedControls(listing: listing, scope: $scope, list: $list, query: $query)
                    .savedRow()
                content(listing)
            }
        }
        .listStyle(.plain)
        .labelStyle(TightLabelStyle())
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .environment(\.defaultMinListRowHeight, 0)
        .softScrollEdges()
        .background(Color.ground)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SavedSearch(text: $query, isOn: (listing?.totalCount ?? 0) > 0))
        .background { SearchPlaceholderInk().frame(width: 0, height: 0).accessibilityHidden(true) }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { moreMenu } }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { finishArrival() }
        }
        .overlay(alignment: .bottom) {
            UndoBar(message: undo?.message) { restore() }
        }
        .task(id: RankKey(revision: store.revision, origin: model.origin, scope: scope, list: list, query: query, data: model.dataState)) {
            await rank()
        }
        .onChange(of: model.tabRequest) { _, request in
            // "See them" after an import: everything, from the top.
            if request?.route == .saved {
                list = nil
                query = ""
                scope = .nearby
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("Import from Google Maps", systemImage: "square.and.arrow.down") { open(.importGoogleMaps) }
            if store.importedPinCount() > 0 {
                Button("Imported places", systemImage: "bookmark") { open(.imported) }
            }
            if PinRefiner.shared.status.unmatched > 0 {
                Button("Places to check", systemImage: "scope") { open(.toCheck) }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("More")
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ listing: SavedListing) -> some View {
        if listing.totalCount == 0 {
            SavedNothingYet { open(.importGoogleMaps) }
                .padding(.top, Space.md)
                .savedRow()
        } else if listing.hits.isEmpty && listing.unplaced.isEmpty {
            SavedNoResult(
                listing: listing, scope: scope, list: list,
                clearQuery: { query = "" },
                widen: { if let wider = scope.wider { scope = wider } },
                allLists: { list = nil },
                open: openItem
            )
            .padding(.top, Space.md)
            .savedRow()
        } else {
            if !listing.hasOrigin {
                SavedLocationPrompt().savedRow()
            }
            let lead = leadHits(listing)
            if !lead.isEmpty {
                SavedLeadPanel(hits: lead, open: openItem)
                    .modifier(ArrivalRow(rank: 0, arrival: arrival))
                    .padding(.top, Space.md)
                    .padding(.bottom, Space.xxs)
                    .savedRow()
            }
            if listing.hasOrigin {
                let sections = listing.sections(droppingFirst: lead.count)
                let offsets = Self.offsets(sections)
                ForEach(sections) { section in
                    SavedBandHeader(title: section.band.title, count: section.hits.count)
                        .padding(.top, section.id == sections.first?.id && lead.isEmpty ? Space.md : Space.lg)
                        .modifier(ArrivalRow(rank: Self.leadCount, arrival: arrival))
                        .savedRow()
                    rows(section.hits, rankOffset: (offsets[section.id] ?? 0) + lead.count)
                }
            } else {
                rows(listing.hits, rankOffset: 0)
            }
            if listing.outsideScope > 0, let wider = scope.wider, listing.query.isEmpty {
                SavedWidenButton(count: listing.outsideScope, wider: wider) { scope = wider }
                    .savedRow()
            }
            if !listing.unplaced.isEmpty {
                SavedBandHeader(
                    title: "Not placed yet",
                    detail: "Directions searches for them by name. Sally places them when there is signal."
                )
                .padding(.top, Space.lg)
                .savedRow()
                rows(listing.unplaced.map { SavedItemHit(item: $0, distanceMeters: 0) }, rankOffset: .max, measured: false)
            }
            Color.clear.frame(height: Space.xl).savedRow()
        }
    }

    private func leadHits(_ listing: SavedListing) -> [SavedItemHit] {
        guard listing.hasOrigin, listing.query.isEmpty else { return [] }
        return Array(listing.hits.prefix(Self.leadCount))
    }

    /// How many rows come before each section, for the arrival's rank order.
    private static func offsets(_ sections: [SavedListing.Section]) -> [Int: Int] {
        var offsets: [Int: Int] = [:]
        var running = 0
        for section in sections {
            offsets[section.id] = running
            running += section.hits.count
        }
        return offsets
    }

    private func rows(_ hits: [SavedItemHit], rankOffset: Int, measured: Bool = true) -> some View {
        let hasOrigin = listing?.hasOrigin ?? false
        return ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
            let item = hit.item
            SavedListRow(
                item: item, meters: measured && hasOrigin ? hit.distanceMeters : nil,
                segment: .at(index, of: hits.count), hiding: list,
                onGo: Directions.isAvailable(for: item) ? { Directions.open(item) } : nil,
                action: { openItem(item) }
            )
            .matchedTransitionSource(id: item.zoomSource, in: zoom)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) { remove(item) } label: {
                    Label("Remove", systemImage: "trash")
                }
            }
            .contextMenu {
                if Directions.isAvailable(for: item) {
                    Button("Directions", systemImage: "arrow.turn.up.right") { Directions.open(item) }
                }
                Button("Remove from your places", systemImage: "trash", role: .destructive) { remove(item) }
            }
            .modifier(ArrivalRow(rank: rankOffset == .max ? .max : rankOffset + index, arrival: arrival))
            .savedRow()
        }
    }

    // MARK: Ranking

    private func rank() async {
        // Typing settles briefly before re-ranking; everything else re-ranks at once.
        let typed = SavedItem.searchable([query.trimmingCharacters(in: .whitespacesAndNewlines)])
        if let listing, listing.query != typed {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
        }
        let items = model.savedItems(in: store)
        let result = await SavedListing.make(items: items, origin: model.origin, scope: scope, list: list, query: query)
        guard !Task.isCancelled else { return }
        listing = result
        startArrivalIfDue(result)
    }

    private struct RankKey: Equatable {
        let revision: Int
        let origin: Coordinate?
        let scope: SavedScope
        let list: String?
        let query: String
        let data: AppModel.DataState
    }

    // MARK: Actions

    private func openItem(_ item: SavedItem) {
        finishArrival()
        open(item.route)
    }

    private func remove(_ item: SavedItem) {
        Haptics.commit()
        switch item.source {
        case .place(let place):
            let note = store.savedPlace(place.id)?.note
            store.unsave(place.id)
            offerUndo(SavedUndo(message: "Removed \(item.name)", restore: .place(id: place.id, note: note)))
        case .pin(let key):
            guard let snapshot = store.removePin(key: key) else { return }
            offerUndo(SavedUndo(message: "Removed \(item.name)", restore: .pin(snapshot)))
        }
    }

    private func offerUndo(_ value: SavedUndo) {
        undo = value
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            undo = nil
        }
    }

    private func restore() {
        guard let undo else { return }
        self.undo = nil
        undoTask?.cancel()
        switch undo.restore {
        case .place(let id, let note): store.save(id, note: note)
        case .pin(let snapshot): store.restorePin(snapshot)
        }
    }

    // MARK: Arrival

    /// Plays the arrival once after an import, when there is something near to show.
    private func startArrivalIfDue(_ result: SavedListing) {
        guard result.hasOrigin, !result.hits.isEmpty, SavedArrival.consume(), !reduceMotion else { return }
        arrival.prepare()
        arrivalTask?.cancel()
        arrivalTask = Task {
            // One frame with the rows held back, then let them go: each carries its delay.
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            arrival.releaseRows()
            try? await Task.sleep(for: .seconds(Arrival.duration))
            guard !Task.isCancelled else { return }
            arrival.end()
        }
    }

    /// Ends the arrival at once: rows at rest.
    private func finishArrival() {
        guard arrival.isPlaying else { return }
        arrivalTask?.cancel()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { arrival.end() }
    }
}

/// What the undo bar can put back.
struct SavedUndo: Equatable {
    enum Restore: Equatable {
        case place(id: String, note: String?)
        case pin(PinSnapshot)
    }

    let message: String
    let restore: Restore
}

extension SavedScope {
    /// The next wider scope, nil for everywhere.
    var wider: SavedScope? {
        switch self {
        case .nearby: .newZealand
        case .newZealand: .everywhere
        case .everywhere: nil
        }
    }
}

extension View {
    /// A full-width row of the Your places list: screen margins, no separator, no background.
    func savedRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Space.screen, bottom: 0, trailing: Space.screen))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Search within Your places: the system field in the navigation bar, once there is anything
/// to search.
private struct SavedSearch: ViewModifier {
    @Binding var text: String
    let isOn: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        if isOn {
            content.searchable(
                text: $text, placement: .navigationBarDrawer(displayMode: .always),
                prompt: typeSize.isAccessibilitySize ? "Search yours" : "Search names, notes and tags"
            )
        } else {
            content
        }
    }
}

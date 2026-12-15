import SallyCore
import SwiftUI

/// The Saved tab: dataset places Malin saved plus his own pins (Google Maps imports and
/// shares), as one collection, nearest first from wherever Sally is measuring.
///
/// His lists run to well over a thousand pins worldwide, so:
/// - the list always has a cut-off ("Within 50 km", "All of New Zealand", "Everywhere"),
///   and an empty cut-off says how many are further and which is nearest;
/// - ranking runs off the main thread on a value snapshot (`SavedListing.make`), the rows
///   are a `List` (lazy and swipeable), and nothing is worked out per frame;
/// - the nearest three stand on a green sign board, the rest follow in distance bands.
///
/// After an import, the first visit plays the arrival: the board settles with its headlight
/// sweep and the nearest rows arrive in order, 40 ms apart, in under a second. Scrolling or
/// opening a place ends it at once; Reduce Motion skips it.
struct SavedView: View {
    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [SavedRoute] = []
    @State private var scope: SavedScope = .nearby
    @State private var list: String?
    @State private var query = ""
    @State private var listing: SavedListing?
    @State private var showImport = false
    @State private var undo: SavedUndo?
    @State private var undoTask: Task<Void, Never>?
    @State private var arrival = Arrival()
    @State private var arrivalTask: Task<Void, Never>?
    @State private var appliedLaunch = false
    @FocusState private var searchFocused: Bool
    @Namespace private var zoom

    /// How many of the nearest stand on the board.
    static let boardCount = 3

    var body: some View {
        NavigationStack(path: $path) {
            List {
                header
                if let listing {
                    controls(listing)
                    content(listing)
                }
            }
            .listStyle(.plain)
            .labelStyle(TightLabelStyle())
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollEdgeBacking()
            .background(Color.surface)
            .toolbarVisibility(.hidden, for: .navigationBar)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { finishArrival() }
            }
            .navigationDestination(for: SavedRoute.self) { route in
                switch route {
                case .place(let place):
                    PlaceDestination(place: place)
                        .navigationTransition(.zoom(sourceID: "place:\(place.id)", in: zoom))
                case .pin(let key):
                    PinDetailView(key: key)
                        .navigationTransition(.zoom(sourceID: "pin:\(key)", in: zoom))
                case .imported:
                    ImportedPlacesView()
                case .toCheck:
                    PlacesToCheckView()
                }
            }
            .sheet(isPresented: $showImport) {
                NavigationStack {
                    GoogleMapsImportView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showImport = false }
                            }
                        }
                }
            }
            .overlay(alignment: .bottom) {
                UndoBar(message: undo?.message) { restore() }
            }
            .task(id: RankKey(revision: store.revision, origin: model.origin, scope: scope, list: list, query: query, data: model.dataState)) {
                // Typing settles briefly before re-ranking; everything else re-ranks at once.
                let typed = SavedItem.searchable([query.trimmingCharacters(in: .whitespacesAndNewlines)])
                if let listing, listing.query != typed {
                    try? await Task.sleep(for: .milliseconds(120))
                    if Task.isCancelled { return }
                }
                let items = model.savedItems(in: store)
                let result = await SavedListing.make(items: items, origin: model.origin, scope: scope, list: list, query: query)
                guard !Task.isCancelled else { return }
                let first = listing == nil
                listing = result
                if first { startArrivalIfDue(result) }
            }
            .onAppear(perform: applyLaunchOptions)
            .onChange(of: model.tabRequest) { _, request in
                if request?.tab == .saved { seeImported() }
            }
        }
    }

    // MARK: Header and controls

    private var header: some View {
        HStack(alignment: .top) {
            ScreenTitle("Saved")
            Spacer(minLength: Space.sm)
            Menu {
                Button("Import from Google Maps", systemImage: "square.and.arrow.down") { showImport = true }
                if store.importedPinCount() > 0 {
                    Button("Imported places", systemImage: "bookmark") { path.append(.imported) }
                }
                if PinRefiner.shared.status.unmatched > 0 {
                    Button("Places to check", systemImage: "scope") { path.append(.toCheck) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .foregroundStyle(Color.ink)
                    .frame(width: 38, height: 38)
                    .background(Color.surfaceRaised, in: .circle)
                    .overlay(Circle().strokeBorder(Color.hairline, lineWidth: 1))
                    .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                    .contentShape(.rect)
            }
            .accessibilityLabel("More")
        }
        .padding(.top, Space.xs)
        .savedRow()
    }

    @ViewBuilder
    private func controls(_ listing: SavedListing) -> some View {
        if listing.totalCount > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                SavedSearchField(text: $query, focus: $searchFocused)
                    .padding(.top, Space.sm)
                if query.isEmpty {
                    chipRow {
                        ForEach(SavedScope.allCases) { option in
                            Chip(option.title, isSelected: scope == option) {
                                scope = option
                            }
                        }
                    }
                }
                if listing.listNames.count > 1 {
                    chipRow {
                        Chip("All lists", systemImage: "list.bullet", isSelected: list == nil) {
                            list = nil
                        }
                        ForEach(listing.listNames, id: \.self) { name in
                            Chip(name, count: listing.listCounts[name], isSelected: list == name) {
                                list = list == name ? nil : name
                            }
                        }
                    }
                }
                countLine(listing)
                    .padding(.top, Space.xxs)
            }
            .savedRow()
        }
    }

    private func chipRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ChipRow(inset: Space.screen) { content() }
            .padding(.horizontal, -Space.screen)
    }

    private func countLine(_ listing: SavedListing) -> some View {
        let shown = listing.hits.count
        return VStack(alignment: .leading, spacing: 3) {
            // One sentence, so at large sizes it wraps as prose with the numeral on the
            // first line's baseline rather than as a column beside the words.
            Text("\(Text(shown.formatted()).fontWeight(.bold).monospacedDigit()) \(countWords(listing))")
                .font(.subheadline)
                .contentTransition(.numericText(value: Double(shown)))
                .foregroundStyle(Color.ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(listing.hits.count) \(countWords(listing))")
            RefinerStatusLine()
        }
        .padding(.horizontal, Space.xxs)
    }

    private func countWords(_ listing: SavedListing) -> String {
        let one = listing.hits.count == 1
        let noun = one ? "place" : "places"
        if !listing.query.isEmpty { return one ? "match" : "matches" }
        let inList = list.map { " in \($0)" } ?? ""
        guard listing.hasOrigin else { return "\(noun)\(inList), A to Z" }
        switch scope {
        case .nearby: return "\(noun)\(inList) within 50 km"
        case .newZealand: return "\(noun)\(inList) in New Zealand"
        case .everywhere: return "\(noun)\(inList), nearest first"
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ listing: SavedListing) -> some View {
        if listing.totalCount == 0 {
            nothingSaved
        } else if listing.hits.isEmpty && listing.unplaced.isEmpty {
            emptyResult(listing)
        } else {
            if !listing.hasOrigin {
                locationPrompt
            }
            let onBoard = boardHits(listing)
            if !onBoard.isEmpty {
                board(onBoard)
            }
            if listing.hasOrigin {
                let sections = listing.sections(droppingFirst: onBoard.count)
                let offsets = Self.offsets(sections)
                ForEach(sections) { section in
                    bandHeader(section, first: section.id == sections.first?.id && onBoard.isEmpty)
                    rows(section.hits, rankOffset: (offsets[section.id] ?? 0) + onBoard.count)
                }
            } else {
                rows(listing.hits, rankOffset: 0)
            }
            if listing.outsideScope > 0, let wider = scope.wider, listing.query.isEmpty {
                widenButton(count: listing.outsideScope, to: wider)
            }
            if !listing.unplaced.isEmpty {
                unplacedSection(listing.unplaced)
            }
            Color.clear.frame(height: Space.xl).savedRow()
        }
    }

    private func boardHits(_ listing: SavedListing) -> [SavedItemHit] {
        guard listing.hasOrigin, listing.query.isEmpty else { return [] }
        return Array(listing.hits.prefix(Self.boardCount))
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

    private func board(_ hits: [SavedItemHit]) -> some View {
        SignBoard(items: hits, playsIntro: arrival.isPlaying) { hit in
            SavedBoardRow(
                item: hit.item, meters: hit.distanceMeters,
                onOpen: { open(hit.item) },
                onGo: { Directions.open(hit.item) }
            )
        }
        .id(arrival.boardID)
        .padding(.top, Space.md)
        .padding(.bottom, Space.xxs)
        .savedRow()
    }

    private func bandHeader(_ section: SavedListing.Section, first: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(section.band.title)
                .signFont(.heading)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.sm)
            Text(section.hits.count.formatted())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.inkSecondary)
                .monospacedDigit()
                .accessibilityLabel("\(section.hits.count) places")
        }
        .padding(.horizontal, Space.xxs)
        .padding(.top, first ? Space.md : Space.lg)
        .padding(.bottom, Space.xs)
        .modifier(ArrivalRow(rank: SavedView.boardCount, arrival: arrival))
        .savedRow()
    }

    private func rows(_ hits: [SavedItemHit], rankOffset: Int) -> some View {
        ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
            savedRow(hit.item, meters: (listing?.hasOrigin ?? false) ? hit.distanceMeters : nil, segment: .at(index, of: hits.count))
                .modifier(ArrivalRow(rank: rankOffset + index, arrival: arrival))
        }
    }

    private func savedRow(_ item: SavedItem, meters: Double?, segment: CardSegment) -> some View {
        SavedListRow(
            item: item, meters: meters, segment: segment, hiding: list,
            onGo: Directions.isAvailable(for: item) ? { Directions.open(item) } : nil,
            action: { open(item) }
        )
        .matchedTransitionSource(id: item.id, in: zoom)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { remove(item) } label: {
                Label("Remove", systemImage: "trash")
            }
        }
        .contextMenu {
            if Directions.isAvailable(for: item) {
                Button("Directions", systemImage: "arrow.turn.up.right") { Directions.open(item) }
            }
            Button("Remove from Saved", systemImage: "trash", role: .destructive) { remove(item) }
        }
        .savedRow()
    }

    private func widenButton(count: Int, to wider: SavedScope) -> some View {
        Button {
            scope = wider
        } label: {
            Text("\(Self.count(count)) further away. Show \(wider.title.lowercasedFirst)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .padding(.top, Space.sm)
        .savedRow()
    }

    @ViewBuilder
    private func unplacedSection(_ items: [SavedItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Not placed yet")
                .signFont(.heading)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Directions searches for them by name. Sally places them when there is signal.")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Space.xxs)
        .padding(.top, Space.lg)
        .padding(.bottom, Space.xs)
        .savedRow()
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            savedRow(item, meters: nil, segment: .at(index, of: items.count))
        }
    }

    // MARK: Empty and blocked states

    private var nothingSaved: some View {
        Card {
            EmptyState(
                symbol: "bookmark",
                title: "Nothing saved yet",
                message: "Save places from their detail screen, or bring in your Google Maps lists. Sally then shows the ones near wherever you are.",
                actionTitle: "Import from Google Maps",
                action: { showImport = true }
            )
        }
        .padding(.top, Space.md)
        .savedRow()
    }

    @ViewBuilder
    private func emptyResult(_ listing: SavedListing) -> some View {
        if !listing.query.isEmpty {
            Card {
                EmptyState(
                    symbol: "magnifyingglass",
                    title: "No saved place matches",
                    message: "Search looks through names, notes, tags and lists, everywhere.",
                    actionTitle: "Clear search",
                    action: { query = "" }
                )
            }
            .padding(.top, Space.sm)
            .savedRow()
        } else if listing.outsideScope > 0, let wider = scope.wider {
            NothingNearCard(
                scope: scope, outside: listing.outsideScope, nearest: listing.nearestOutside,
                listName: list, widenTitle: "Show \(wider.title.lowercasedFirst)",
                widen: { scope = wider },
                open: { open($0) }
            )
            .padding(.top, Space.md)
            .savedRow()
        } else {
            Card {
                EmptyState(
                    symbol: "line.3.horizontal.decrease",
                    title: "Nothing in this list here",
                    message: "Choose another list, or show all lists.",
                    actionTitle: "All lists",
                    action: { list = nil }
                )
            }
            .padding(.top, Space.sm)
            .savedRow()
        }
    }

    private var locationPrompt: some View {
        Label {
            Text("No location yet, so these are A to Z. Turn on location, or plan around a town on Now, to see what is near.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "location.slash")
        }
        .font(.subheadline)
        .foregroundStyle(Color.inkSecondary)
        .padding(.horizontal, Space.xxs)
        .padding(.vertical, Space.sm)
        .savedRow()
    }

    // MARK: Actions

    private func open(_ item: SavedItem) {
        finishArrival()
        switch item.source {
        case .place(let place): path.append(.place(place))
        case .pin(let key): path.append(.pin(key))
        }
    }

    /// "See them" after an import, from here or from Settings: the import closes and the
    /// list shows everything from the top.
    private func seeImported() {
        showImport = false
        list = nil
        query = ""
        path = []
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
        guard SavedArrival.consume(), !reduceMotion, result.hasOrigin, !result.hits.isEmpty else { return }
        arrival.prepare()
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

    /// Ends the arrival at once: rows at rest, count at its total.
    private func finishArrival() {
        guard arrival.isPlaying else { return }
        arrivalTask?.cancel()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { arrival.end() }
    }

    private func applyLaunchOptions() {
        guard !appliedLaunch else { return }
        appliedLaunch = true
        if LaunchOptions.current.openImport { showImport = true }
    }

    private static func count(_ n: Int) -> String {
        n == 1 ? "1 saved place is" : "\(n.formatted()) saved places are"
    }

    private struct RankKey: Equatable {
        let revision: Int
        let origin: Coordinate?
        let scope: SavedScope
        let list: String?
        let query: String
        let data: AppModel.DataState
    }
}

/// Where the Saved stack goes.
enum SavedRoute: Hashable {
    case place(Place)
    case pin(String)
    case imported
    case toCheck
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

// MARK: - Nothing nearby

/// "Nothing saved within 50 km": how many are further, the nearest of them as a row to open
/// or go to, and one tap to widen. A dashed outline, like a road not yet driven.
private struct NothingNearCard: View {
    let scope: SavedScope
    let outside: Int
    let nearest: SavedItemHit?
    let listName: String?
    let widenTitle: String
    let widen: () -> Void
    let open: (SavedItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title)
                    .signFont(.heading)
                    .foregroundStyle(Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(outside.formatted()) further away\(listName.map { " in \($0)" } ?? "").")
                    .font(.body)
                    .foregroundStyle(Color.inkSecondary)
            }
            if let nearest {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Nearest")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)
                        .padding(.horizontal, Space.xxs)
                    SavedListRow(
                        item: nearest.item, meters: nearest.distanceMeters, segment: .only, hiding: listName,
                        onGo: Directions.isAvailable(for: nearest.item) ? { Directions.open(nearest.item) } : nil,
                        action: { open(nearest.item) }
                    )
                }
            }
            InkButton(widenTitle, systemImage: "scope", action: widen)
        }
        .padding(Space.md)
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
                .strokeBorder(Color.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
        )
    }

    private var title: String {
        switch scope {
        case .nearby: "Nothing saved within 50 km"
        case .newZealand: "Nothing saved in New Zealand"
        case .everywhere: "Nothing saved"
        }
    }
}

// MARK: - Arrival

/// The once-after-import moment, as view state.
struct Arrival: Equatable {
    private(set) var isPlaying = false
    private(set) var rowsReleased = true
    /// Changes when the moment starts so the board replays its intro.
    private(set) var boardID = 0
    /// Rows past this many (after the board) appear at once: the stagger is for the screen.
    static let staggeredRows = 8

    /// When the rows start, as the board finishes settling.
    static let rowDelay = 0.3

    /// The whole moment: the last staggered row has landed.
    static let duration = rowDelay + Double(staggeredRows) * Motion.rowStagger + 0.35

    mutating func prepare() {
        isPlaying = true
        rowsReleased = false
        boardID += 1
    }

    mutating func releaseRows() { rowsReleased = true }

    mutating func end() {
        isPlaying = false
        rowsReleased = true
    }
}

/// Holds a row back and lets it arrive in rank order while the arrival plays: a short lift
/// and fade, `Motion.rowStagger` apart, starting as the board finishes settling.
private struct ArrivalRow: ViewModifier {
    let rank: Int
    let arrival: Arrival

    func body(content: Content) -> some View {
        let order = max(0, rank - SavedView.boardCount)
        let staggered = order < Arrival.staggeredRows
        let held = !arrival.rowsReleased && staggered
        content
            .opacity(held ? 0 : 1)
            .offset(y: held ? 16 : 0)
            .animation(
                arrival.isPlaying && staggered ? Motion.rowSettle.delay(Arrival.rowDelay + Double(order) * Motion.rowStagger) : nil,
                value: arrival.rowsReleased
            )
    }
}

private extension SavedScope {
    /// The next wider scope, nil for everywhere.
    var wider: SavedScope? {
        switch self {
        case .nearby: .newZealand
        case .newZealand: .everywhere
        case .everywhere: nil
        }
    }
}

private extension String {
    /// "All of New Zealand" to "all of New Zealand".
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

private extension View {
    /// A full-width row of the Saved list: screen margins, no separator, no background.
    func savedRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Space.screen, bottom: 0, trailing: Space.screen))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Zoom source for a saved row only when it is a dataset place (pins have no detail screen).
struct SavedZoomSource: ViewModifier {
    let id: String?
    let zoom: Namespace.ID

    func body(content: Content) -> some View {
        if let id {
            content.matchedTransitionSource(id: id, in: zoom)
        } else {
            content
        }
    }
}

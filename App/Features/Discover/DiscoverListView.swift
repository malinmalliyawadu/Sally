import SallyCore
import SwiftUI

/// Every thing of one kind in reach, pushed from Search's places to see: "all the walks near
/// here". Best first (notability blended with distance): the best leads big with its photo
/// and Directions, the rest follow as rows with their photos where Sally has them. The reach
/// control sits on top and, for walks, filters by length and grade. Where nothing is in the
/// first reach, it looks further by itself.
struct DiscoverListView: View {
    let kind: PlaceKind
    let zoom: Namespace.ID
    let open: (Place) -> Void

    @Environment(AppModel.self) private var model
    @State private var reach: DiscoverReach
    @State private var length: WalkLengthFilter
    @State private var grade: WalkGradeFilter
    @State private var listing: DiscoverListing?
    /// Widening by itself happens once, on the first load: after that the reach is his.
    @State private var mayWiden = true

    init(kind: PlaceKind, initialReach: DiscoverReach, zoom: Namespace.ID, open: @escaping (Place) -> Void) {
        self.kind = kind
        self.zoom = zoom
        self.open = open
        _reach = State(initialValue: initialReach)
        let launch = DiscoverLaunch.current
        let launched = launch.kind == kind
        _length = State(initialValue: launched ? launch.walkLength ?? .any : .any)
        _grade = State(initialValue: launched ? launch.walkGrade ?? .any : .any)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(kind.pluralName)
                ReachChips(reach: $reach)
                    .padding(.horizontal, -Space.screen)
                    .padding(.top, Space.sm)
                if kind == .walk {
                    walkFilters
                }
                if let listing {
                    Text(countLine(listing))
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, Space.xxs)
                        .padding(.top, Space.md)
                        .padding(.bottom, Space.xs)
                        .contentTransition(.numericText())
                    rows(listing)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .background(Color.ground)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Query(reach: reach, length: length, grade: grade, origin: model.origin)) { await load() }
    }

    private struct Query: Hashable {
        let reach: DiscoverReach
        let length: WalkLengthFilter
        let grade: WalkGradeFilter
        let origin: Coordinate?
    }

    private var walkFilters: some View {
        VStack(alignment: .leading, spacing: 0) {
            ChipRow(inset: Space.screen) {
                ForEach(WalkLengthFilter.allCases) { option in
                    Chip(option.title, systemImage: option == .any ? "clock" : nil, isSelected: length == option) {
                        withAnimation(Motion.change) { length = option }
                    }
                }
            }
            ChipRow(inset: Space.screen) {
                ForEach(WalkGradeFilter.allCases) { option in
                    Chip(option.title, systemImage: option == .any ? "figure.hiking" : nil, isSelected: grade == option) {
                        withAnimation(Motion.change) { grade = option }
                    }
                }
            }
        }
        .padding(.horizontal, -Space.screen)
    }

    @ViewBuilder
    private func rows(_ listing: DiscoverListing) -> some View {
        // A place of mourning keeps its place in the list, but never headlines it.
        if let lead = listing.hits.first(where: \.place.suitsADayOut) ?? listing.hits.first {
            let rest = listing.hits.filter { $0.id != lead.id }
            VStack(alignment: .leading, spacing: Space.md) {
                DiscoverLead(hit: lead) { open(lead.place) }
                    .matchedTransitionSource(id: lead.place.id, in: zoom)
                    .id(lead.id)
                if !rest.isEmpty {
                    Card {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rest.enumerated()), id: \.element.id) { index, hit in
                                if index > 0 { CardDivider() }
                                DiscoverRow(hit: hit) { open(hit.place) }
                                    .matchedTransitionSource(id: hit.place.id, in: zoom)
                            }
                        }
                    }
                }
            }
        } else {
            Card {
                EmptyState(
                    symbol: kind.symbolName,
                    title: listing.unfilteredCount == 0 ? "No \(kind.pluralName.lowercased()) \(reach.phrase)" : "None match",
                    message: emptyMessage(listing),
                    actionTitle: emptyActionTitle(listing),
                    action: emptyAction(listing)
                )
            }
        }
    }

    private func countLine(_ listing: DiscoverListing) -> String {
        let name = listing.hits.count == 1 ? kind.displayName.lowercased() : kind.pluralName.lowercased()
        let shown = listing.hits.count >= DiscoverSnapshot.countCap ? "\(DiscoverSnapshot.countCap)+" : "\(listing.hits.count)"
        let filtered = listing.hits.count < listing.unfilteredCount ? " of \(listing.unfilteredCount)" : ""
        return "\(shown)\(filtered) \(name) \(reach.phrase), best first"
    }

    private func emptyMessage(_ listing: DiscoverListing) -> String {
        if listing.unfilteredCount > 0 { return "Try another length or grade." }
        if reach.wider != nil { return "Look further out, or plan around a town further along." }
        return "Plan around a town further along to see what is there."
    }

    private func emptyActionTitle(_ listing: DiscoverListing) -> String? {
        if listing.unfilteredCount > 0 { return "Show all walks" }
        return reach.wider == nil ? nil : "Look further"
    }

    private func emptyAction(_ listing: DiscoverListing) -> (() -> Void)? {
        if listing.unfilteredCount > 0 {
            return { withAnimation(Motion.change) { length = .any; grade = .any } }
        }
        guard let wider = reach.wider else { return nil }
        return { withAnimation(Motion.change) { reach = wider } }
    }

    private func load() async {
        guard let origin = model.origin else { return }
        let result = await DiscoverListing.make(
            catalog: model.catalog, kind: kind, origin: origin, reach: reach, length: length, grade: grade
        )
        guard !Task.isCancelled else { return }
        if mayWiden, result.unfilteredCount == 0, let wider = reach.wider {
            reach = wider
            return
        }
        mayWiden = false
        withAnimation(listing == nil ? nil : Motion.change) { listing = result }
    }
}

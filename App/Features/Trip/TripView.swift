import SallyCore
import SwiftUI

/// The Trip tab: the wall. At the top, the whole country with his trail on it and the nights
/// in Sally lettered big; under it, a print of every place he has slept, newest first, pinned
/// up like posters in a van. Tonight leads while it is in progress. A print opens the stay
/// full screen with a zoom.
///
/// Empty, the wall holds one blank print that says what will go there and the switch that
/// turns the trip log on. Stored only on the phone (`TripLog`).
struct TripView: View {
    @Namespace private var wall
    @State private var path: [String] = []
    @State private var addingNight = false
    @State private var deleted: TripLog.Stay?
    @State private var appliedLaunch = false
    /// The head has scrolled away under the bar: the bar takes the wall's ink.
    @State private var pastHead = false

    private var log: TripLog { .shared }

    /// The wall's own stock: deep ink by day, the night ground by night, so paper borders
    /// always stand out.
    static let wallInk = Color(light: 0x143B4E, dark: 0x0C2634)

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { outer in
                let width = outer.size.width
                let screenHeight = outer.size.height + outer.safeAreaInsets.top + outer.safeAreaInsets.bottom
                // Shorter on an empty wall, so the switch that starts it is on the first screen.
                let headHeight = (screenHeight * (log.stays.isEmpty ? 0.53 : 0.66)).rounded()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        TripHead(
                            stays: log.stays, trail: log.trail, nightCount: log.nightCount,
                            now: AppClock.now, width: width, height: headHeight,
                            topInset: outer.safeAreaInsets.top
                        )
                        wallContent(width: width - Space.screen * 2)
                            .padding(.horizontal, Space.screen)
                            .padding(.bottom, Space.xl)
                    }
                }
                .scrollIndicators(.hidden)
                .scrollEdgeEffectHidden(true, for: .top)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top > headHeight - outer.safeAreaInsets.top
                } action: { _, past in
                    pastHead = past
                }
                .ignoresSafeArea(edges: .top)
            }
            .background(Self.wallInk)
            .toolbarBackground(Self.wallInk, for: .navigationBar)
            .toolbarBackgroundVisibility(pastHead ? .visible : .hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            // The head and the wall under the bar are deep ink in both schemes.
            .statusBarInk(on: .dark)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add a night", systemImage: "plus") { addingNight = true }
                }
            }
            .overlay(alignment: .bottom) {
                UndoBar(message: deleted == nil ? nil : "Stay deleted") { undoDelete() }
            }
            .navigationDestination(for: String.self) { id in
                StayView(stayID: id) { delete($0) }
                    .navigationTransition(.zoom(sourceID: id, in: wall))
            }
        }
        .sheet(isPresented: $addingNight) {
            AddStaySheet { id in path = [id] }
        }
        .task(id: deleted?.id) {
            guard deleted != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.exit) { deleted = nil }
        }
        .onChange(of: log.stays.map(\.id), initial: true) { openLaunchStay() }
    }

    @ViewBuilder
    private func wallContent(width: CGFloat) -> some View {
        let state = log.state
        if log.stays.isEmpty {
            BlankPoster(state: state, width: width)
                .environment(\.colorScheme, .light)
        } else {
            VStack(alignment: .leading, spacing: WallLayout.gap) {
                if let since = sinceLine {
                    Text(since)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.paperDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, Space.xxs)
                }
                if state != .recording {
                    TripLogNotice(state: state)
                        .environment(\.colorScheme, .light)
                }
                TripWall(stays: log.stays, width: width, now: AppClock.now, namespace: wall) { stay in
                    path.append(stay.id)
                }
            }
        }
    }

    /// "Since 25 November, at least 1,700 km in straight lines from stop to stop."
    private var sinceLine: String? {
        guard let first = log.stays.last else { return nil }
        let since = "Since \(TripText.day(first.firstNight, now: AppClock.now))"
        guard let distance = log.distanceText else { return since + "." }
        return "\(since), \(distance) in straight lines from stop to stop."
    }

    // MARK: Deleting

    private func delete(_ stay: TripLog.Stay) {
        path.removeAll()
        log.delete(stay.id)
        withAnimation(Motion.enter) { deleted = stay }
    }

    /// Brings a deleted stay back. One Sally noted is restored as it was; one he added by
    /// hand is added again with the same nights, place, name and note.
    private func undoDelete() {
        guard let stay = deleted else { return }
        if stay.isManual {
            let id = log.addStay(firstNight: stay.firstNight, nights: stay.nights, coordinate: stay.coordinate,
                                 placeID: stay.placeIsUserSet ? stay.placeID : nil, name: stay.isNamedByUser ? stay.name : nil)
            if let note = stay.note { log.setNote(note, for: id) }
        } else {
            log.restore(stay.id)
        }
        withAnimation(Motion.exit) { deleted = nil }
    }

    // MARK: Launch

    /// `-sallyStay <index>`: opens that stay once the trip has loaded, and again if a seeded
    /// trip is written over it at launch (which gives its stays new ids).
    private func openLaunchStay() {
        #if DEBUG
        guard let index = LaunchOptions.current.stayIndex, log.stays.indices.contains(index) else { return }
        let id = log.stays[index].id
        if !appliedLaunch || (path.count == 1 && !log.stays.contains { $0.id == path[0] }) {
            appliedLaunch = true
            path = [id]
        }
        #endif
    }
}

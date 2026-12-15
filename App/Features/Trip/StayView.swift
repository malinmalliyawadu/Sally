import SallyCore
import SwiftUI

/// One stay, full screen: its poster big under the status bar, in the light of the evening
/// he got there, with the name and nights on its sky. Under it on the quiet ground: when he
/// got there, what he wrote, the camp it was at, what he stopped at nearby and what else is
/// close by, and the edits (rename, note, the right camp, delete). Shares as a poster.
struct StayView: View {
    let stayID: String
    let onDelete: (TripLog.Stay) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renaming = false
    @State private var draftName = ""
    @State private var sheet: Sheet?
    @State private var pushed: Place?
    @State private var shareImage: UIImage?
    /// The poster has scrolled away: the bar turns to ground with the name.
    @State private var pastArt = false

    private enum Sheet: String, Identifiable {
        case note
        case place
        var id: String { rawValue }
    }

    var body: some View {
        if let stay = TripLog.shared.stays.first(where: { $0.id == stayID }) {
            screen(stay)
        } else {
            Color.ground.ignoresSafeArea()
        }
    }

    private func screen(_ stay: TripLog.Stay) -> some View {
        let light = stay.light
        let now = AppClock.now
        return GeometryReader { outer in
            let screenHeight = outer.size.height + outer.safeAreaInsets.top + outer.safeAreaInsets.bottom
            let artHeight = (screenHeight * 0.66).rounded()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    poster(stay, light: light, width: outer.size.width, height: artHeight, topInset: outer.safeAreaInsets.top, now: now)
                    details(stay, now: now)
                        .padding(.horizontal, Space.screen)
                        .padding(.top, Space.lg)
                        .padding(.bottom, Space.xl)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.ground)
                }
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y > artHeight - outer.safeAreaInsets.top
            } action: { _, past in
                withAnimation(Motion.change) { pastArt = past }
            }
        }
        .background(Color.ground)
        .navigationTitle(pastArt ? stay.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.ground, for: .navigationBar)
        .toolbarBackgroundVisibility(pastArt ? .visible : .hidden, for: .navigationBar)
        .toolbarColorScheme(pastArt ? nil : (light.isDark ? .dark : .light), for: .navigationBar)
        .toolbarVisibility(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .statusBarInk(on: pastArt ? nil : (light.isDark ? .dark : .light))
        .navigationDestination(item: $pushed) { PlaceDestination(place: $0) }
        .alert("Name this stay", isPresented: $renaming) {
            TextField("Name", text: $draftName)
                .textInputAutocapitalization(.words)
            Button("Save") { TripLog.shared.rename(stay.id, to: draftName) }
            if stay.isNamedByUser {
                Button("Use Sally's name") { TripLog.shared.rename(stay.id, to: nil) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .note: StayNoteSheet(stay: stay)
            case .place: StayPlacePicker(stay: stay)
            }
        }
        .task(id: ShareKey(name: stay.name, dates: TripText.nightsAndDates(stay, now: now), label: stay.nightsLabel, light: light)) {
            shareImage = await StayShareCard.render(stay: stay, light: light, now: now)
        }
    }

    private struct ShareKey: Hashable {
        let name: String
        let dates: String
        let label: String
        let light: LandLight
    }

    // MARK: Poster

    private func poster(_ stay: TripLog.Stay, light: LandLight, width: CGFloat, height: CGFloat, topInset: CGFloat, now: Date) -> some View {
        let parallax = !reduceMotion
        return ZStack(alignment: .topLeading) {
            LandPoster(stay.posterSubject, light: light, horizon: 0.62, van: 1)
                .frame(width: width, height: height)
                .clipped()
                .visualEffect { content, geometry in
                    let y = geometry.frame(in: .scrollView).minY
                    let pull = max(0, y)
                    let shift = y > 0 ? -y : (parallax ? -y / 2 : 0)
                    return content
                        .scaleEffect((height + pull) / height, anchor: .top)
                        .offset(y: shift)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                PosterTitle(stay.name, width: width - Space.screen * 2, maxSize: 88)
                    .foregroundStyle(light.titleInk)
                Text(TripText.nightsAndDates(stay, now: now))
                    .font(.headline)
                    .foregroundStyle(light.secondaryInk)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, topInset + 52)
            .accessibilityElement(children: .combine)
            .artTypeLimit()
        }
        .frame(width: width, height: height, alignment: .top)
    }

    // MARK: Details

    private func details(_ stay: TripLog.Stay, now: Date) -> some View {
        let place = stay.placeID.flatMap(model.place(id:))
        return VStack(alignment: .leading, spacing: Space.xl) {
            facts(stay)
            actions(stay)
            if let note = stay.note {
                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionHeader("Your note", actionTitle: "Edit") { sheet = .note }
                    Text(note)
                        .font(.body)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Space.xxs)
                }
            }
            whereSheStood(stay, place: place, now: now)
            let stopped = stoppedAt(stay)
            if !stopped.isEmpty {
                placeList("You stopped at", hits: stopped, now: now)
            }
            let close = closeBy(stay, excluding: Set(stopped.map(\.id)))
            if !close.isEmpty {
                placeList("Close by", hits: close, now: now)
            }
            QuietTextButton("Delete this stay", role: .destructive) {
                Haptics.commit()
                onDelete(stay)
            }
        }
    }

    private func facts(_ stay: TripLog.Stay) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(stay.nightsLabel)
                .lettering(.heading)
                .foregroundStyle(Color.textPrimary)
            Group {
                if stay.isManual {
                    Label("Added by hand", systemImage: "hand.point.up.left")
                } else {
                    Label("Got here at \(Format.time(stay.arrival))", systemImage: "clock")
                }
            }
            .labelStyle(TightLabelStyle())
            .font(.subheadline)
            .foregroundStyle(Color.textSecondary)
        }
        .padding(.horizontal, Space.xxs)
    }

    private func actions(_ stay: TripLog.Stay) -> some View {
        HStack(spacing: Space.xs) {
            ActionTile("Rename", systemImage: "character.cursor.ibeam") {
                draftName = stay.isNamedByUser ? stay.name : ""
                renaming = true
            }
            ActionTile(stay.note == nil ? "Add a note" : "Note", systemImage: "square.and.pencil") { sheet = .note }
            if let shareImage {
                let image = Image(uiImage: shareImage)
                ShareLink(item: image, preview: SharePreview(stay.name, image: image)) {
                    ActionTileFace(title: "Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Share")
            } else {
                ActionTileFace(title: "Share", systemImage: "square.and.arrow.up")
                    .opacity(0.5)
                    .accessibilityLabel("Share, getting the poster ready")
            }
        }
    }

    @ViewBuilder
    private func whereSheStood(_ stay: TripLog.Stay, place: Place?, now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader(place == nil ? "Where she stood" : "The camp", actionTitle: place == nil ? "Choose a camp" : "Change") {
                sheet = .place
            }
            if let place {
                Card {
                    PlaceRow(place: place, meters: Geo.distance(stay.coordinate, place.coordinate)) { pushed = place }
                }
            } else {
                Text(whereText(stay))
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.xxs)
            }
        }
    }

    private func whereText(_ stay: TripLog.Stay) -> String {
        if let town = model.gazetteer.nearest(to: stay.coordinate) {
            return "Not at a camp Sally knows. \(Format.distance(town.distanceMeters)) from \(town.town.name)."
        }
        return "Not at a camp Sally knows."
    }

    private func placeList(_ title: String, hits: [PlaceHit], now: Date) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader(title)
            Card {
                ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                    if index > 0 { CardDivider() }
                    PlaceRow(place: hit.place, meters: hit.distanceMeters) { pushed = hit.place }
                }
            }
        }
    }

    // MARK: Nearby, from the data

    /// Things worth seeing within reach of the stay that a daytime stop of his reached.
    private func stoppedAt(_ stay: TripLog.Stay) -> [PlaceHit] {
        let visited = TripLog.shared.visitedPlaceIDs
        guard !visited.isEmpty else { return [] }
        return model.catalog.nearest(PlaceKind.discoveryKinds, to: stay.coordinate, limit: 3, within: Self.reach) {
            visited.contains($0.id)
        }
    }

    /// The most notable things worth seeing within reach, nearest of those first.
    private func closeBy(_ stay: TripLog.Stay, excluding: Set<String>) -> [PlaceHit] {
        model.catalog.nearest(PlaceKind.discoveryKinds, to: stay.coordinate, limit: 40, within: Self.reach)
            .filter { !excluding.contains($0.id) }
            .sorted { ($0.place.sight?.notability ?? 0) > ($1.place.sight?.notability ?? 0) }
            .prefix(4)
            .sorted { $0.distanceMeters < $1.distanceMeters }
    }

    /// How far "nearby" reaches from where she stood.
    private static let reach: Double = 25_000
}

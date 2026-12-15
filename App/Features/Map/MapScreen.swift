import SallyCore
import SwiftUI
import simd

/// The Map tab: Sally's own land, full screen. A lens decides what stands on it; cards along
/// the foot flick through the best few and the camera flies to each. After dark the land
/// goes to night inks and the camps light like lamps.
///
/// The screen's body never reads the camera, so a moving map redraws only the land and the
/// marker layer, and a still map draws nothing at all.
struct MapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(UserStore.self) private var store
    @Environment(ETAService.self) private var eta
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var controller = LandMapController(
        spanKilometres: 4_000, light: LandLight(at: Coordinate(lat: -41.3, lon: 173.3), date: AppClock.now)
    )
    @State private var lens = LaunchOptions.current.mapLens.flatMap(MapLens.init(rawValue:)) ?? .opening
    /// The ranked few, best first, each with a card; a marker he tapped joins them at the front.
    @State private var cards: [MapSpot] = []
    @State private var cardsReady = false
    @State private var field: [MapMarker] = []
    @State private var selectedID: String?
    /// Where the cards are ranked from when he asked for "Look here"; nil follows him.
    @State private var lookHere: Coordinate?
    @State private var detail: MapSpot?
    @State private var lamps = false
    /// The map's light, kept here so cards can paint in it without the screen reading the camera.
    @State private var cardLight = LandLight.typical(.day)
    /// The clock and battery's ink, chosen from the land actually under them.
    @State private var statusInk: ColorScheme = .dark
    /// True once the camera has come to rest after the opening.
    @State private var landed = false
    /// Full-screen size and safe area, for keeping names clear of the chrome.
    @State private var screen = ScreenFrame()
    /// What the field was last fetched for, so small camera moves do not fetch again.
    @State private var fieldRequest: FieldRequest?
    @State private var fieldTask: Task<Void, Never>?

    /// Set when a selection is made by code (a marker tap, a new lens), so the carousel
    /// moving to it does not also fly the camera.
    @State private var selectingByCode = false
    /// Set by a new lens: frame him and the first cards when they arrive.
    @State private var frameNextCards = false

    /// The opening flight, from the whole country down to him, plays once per launch.
    private static var opened = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    land
                    chrome
                }
                .onAppear {
                    screen = ScreenFrame(geo)
                    openIfReady()
                }
                .onChange(of: geo.size) { screen = ScreenFrame(geo) }
                .onChange(of: geo.safeAreaInsets) { screen = ScreenFrame(geo) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .statusBarInk(on: statusInk)
            .navigationDestination(item: $detail) { spot in
                switch spot.target {
                case .place(let place): PlaceDestination(place: place)
                case .saved(let item):
                    if case .pin(let key) = item.source { PinDetailView(key: key) }
                }
            }
        }
        .task(id: rankKey) { await rank() }
        .onChange(of: model.origin == nil) { openIfReady() }
        .onAppear { openIfReady() }
        .task { await keepLight() }
        .onChange(of: selectedID) { _, id in selectionChanged(id) }
        // The land can arrive after the camera settled: read the strip under the clock again.
        .onChange(of: controller.hasLand) { updateStatusInk() }
    }

    // MARK: - The land

    private var land: some View {
        LandMap(controller) { projection in
            markerLayer(projection)
        }
        .ignoresSafeArea()
        // The land fills the window, so window points are the land's own points.
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { tapped($0.location) })
        .background { CameraWatcher(controller: controller, onSettle: cameraSettled) }
    }

    private func layout(_ projection: LandMapProjection) -> MarkerLayout {
        MarkerLayout.make(
            spots: MapSpots(ranked: cards, field: field), cards: cards, selectedID: selectedID,
            origin: model.origin, lamps: lamps, labelOrder: labelOrder, hiddenAbove: screen.lensBottom,
            projection: projection
        )
    }

    private func markerLayer(_ projection: LandMapProjection) -> some View {
        #if DEBUG
        let started = CACurrentMediaTime()
        let layout = layout(projection)
        MapStats.shared.layout(seconds: CACurrentMediaTime() - started)
        #else
        let layout = layout(projection)
        #endif
        return MarkerCanvas(layout: layout, names: names, keepOut: screen.keepOut)
    }

    /// The names that may stand on the land: the selected one, then the cards in order. After
    /// dark the camp nearest him reads first.
    private var labelOrder: [String] {
        var order = cards.map(\.id)
        if lamps, let origin = model.origin {
            order.sort { a, b in
                let sa = cards.first { $0.id == a }!, sb = cards.first { $0.id == b }!
                if sa.isCamp != sb.isCamp { return sa.isCamp }
                return Geo.distance(origin, sa.coordinate) < Geo.distance(origin, sb.coordinate)
            }
        }
        return order
    }

    private var names: [String: String] {
        Dictionary(cards.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            LensBar(items: MapLens.allCases.map(\.item), selection: lensBinding)
                .padding(.top, ScreenFrame.lensTop)
            HStack {
                Spacer()
                VStack(spacing: Space.xs) {
                    RoundButton("Back to me", systemImage: "location.fill") { backToMe() }
                        .disabled(model.origin == nil)
                        .opacity(model.origin == nil ? 0.5 : 1)
                    CompassButton(controller: controller) {
                        controller.setView(bearing: 0, pitch: 0)
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.sm)
            Spacer(minLength: 0)
            LookHereButton(controller: controller, from: rankOrigin, isActive: landed && cardsReady) { lookHereTapped() }
                .padding(.bottom, Space.sm)
            carousel
                .padding(.bottom, ScreenFrame.cardsBottom)
        }
    }

    private var lensBinding: Binding<String> {
        Binding(
            get: { lens.rawValue },
            set: { raw in
                guard let next = MapLens(rawValue: raw), next != lens else { return }
                frameNextCards = true
                field = []
                lens = next
            }
        )
    }

    @ViewBuilder
    private var carousel: some View {
        if cardsReady, cards.isEmpty {
            Panel(lamps ? .paper : .ink) {
                Label(lens.emptyMessage, systemImage: lens.symbol)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Space.screen)
            .artTypeLimit()
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: ScreenFrame.cardGap) {
                    ForEach(cards) { spot in
                        card(spot)
                            .containerRelativeFrame(.horizontal) { width, _ in width - ScreenFrame.cardInset }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selectedID, anchor: .leading)
            .contentMargins(.horizontal, Space.screen, for: .scrollContent)
            .scrollIndicators(.hidden)
            .frame(height: PlaceCard.height)
            .opacity(cardsReady ? 1 : 0)
        }
    }

    private func card(_ spot: MapSpot) -> some View {
        let meters = model.origin.map { Geo.distance($0, spot.coordinate) }
        return PlaceCard(
            spot: spot, meters: meters,
            // A roughly placed pin has no honest drive time.
            drive: spot.isApproximate ? nil : meters.map { drive(to: spot, meters: $0) },
            stock: lamps ? .paper : .ink, light: cardLight, now: AppClock.now,
            open: { detail = spot },
            go: {
                switch spot.target {
                case .place(let place): Directions.open(place)
                case .saved(let item): Directions.open(item)
                }
            }
        )
    }

    private func drive(to spot: MapSpot, meters: Double) -> DriveTime {
        guard let place = spot.place else {
            return model.origin.map { .estimate(from: $0, to: spot.coordinate) } ?? .estimate(meters: meters)
        }
        return eta.driveTime(to: PlaceHit(place: place, distanceMeters: meters), from: model.origin)
    }

    // MARK: - Ranking

    /// Where the cards rank from: "Look here", else him, else the middle of the country.
    private var rankOrigin: Coordinate? { lookHere ?? model.origin }

    private struct RankKey: Hashable {
        let lens: MapLens
        let from: Coordinate?
        let profile: TravelProfile
        let ready: Bool
        let saved: Int
    }

    private var rankKey: RankKey {
        // Re-rank when he has moved far enough for the answers to change, not on every fix.
        let from = rankOrigin.map { Coordinate(lat: ($0.lat * 400).rounded() / 400, lon: ($0.lon * 400).rounded() / 400) }
        return RankKey(
            lens: lens, from: from, profile: model.profile, ready: model.dataState == .ready,
            saved: lens == .yours ? store.revision : 0
        )
    }

    private var searchInput: MapSearch.Input {
        MapSearch.Input(lens: lens, catalog: model.catalog, profile: model.profile, saved: lens == .yours ? savedItems : [])
    }

    private var savedItems: [SavedItem] {
        store.savedPlaces().compactMap { saved in
            model.place(id: saved.placeID).map { SavedItem(place: $0, note: saved.note) }
        } + store.pinItems()
    }

    private func rank() async {
        guard model.dataState == .ready, let from = rankOrigin ?? (model.origin == nil ? controller.center : nil) else { return }
        // The catalogue's order at every hour: Sleep ranks free first.
        let ranked = await MapSearch.ranked(searchInput, from: from)
        guard !Task.isCancelled else { return }
        let keep = selectedID.flatMap { id in ranked.contains { $0.id == id } ? id : nil }
        cards = ranked
        cardsReady = true
        fieldRequest = nil
        refreshField()
        select(keep ?? Self.launchSelection(in: ranked) ?? ranked.first?.id)
        openIfReady()
        if frameNextCards {
            frameNextCards = false
            frameCards()
        }
        if let origin = model.origin {
            let hits = ranked.prefix(ETAService.batchSize).compactMap { spot in
                spot.place.map { PlaceHit(place: $0, distanceMeters: Geo.distance(origin, $0.coordinate)) }
            }
            await eta.refresh(hits, from: origin)
        }
    }

    private static var launchSelectionUsed = false

    private static func launchSelection(in ranked: [MapSpot]) -> String? {
        guard !launchSelectionUsed, let index = LaunchOptions.current.mapSelect else { return nil }
        launchSelectionUsed = true
        return ranked.indices.contains(index) ? ranked[index].id : nil
    }

    // MARK: - The field

    private struct FieldRequest: Equatable {
        let lens: MapLens
        let center: Coordinate
        let radius: Double
        let cell: Double
        let cards: [String]
    }

    private func cameraSettled() {
        #if DEBUG
        MapStats.shared.note(String(format: "settled span %.1f km, pitch %.0f, bearing %.0f", controller.spanKilometres, controller.pitch, controller.bearing))
        #endif
        if Self.opened, !landed { landed = true }
        refreshField()
        updateLight()
        updateStatusInk()
    }

    /// Reads the land under the status bar (sea, lake, land or snow, in the light's inks) and
    /// sets the clock to whichever of black or white reads better on it. Only when the camera
    /// has settled, so it never flickers while moving.
    private func updateStatusInk() {
        let projection = controller.projection
        let width = screen.size.width, top = max(screen.insets.top, 20)
        guard width > 0, let frame = projection.frame else { return }
        let field = projection.field
        let light = controller.light
        let inks = LandMapInks.map(light.mood)
        let sun = simd_normalize(LandMapRenderer.mapLight(light))
        let bands: [Double] = [430, 720, 1150, 1750]
        // The ink the land shader puts at a grid point: water, or the height band, lit or in
        // shade by the same broad light.
        func ink(at g: SIMD2<Double>) -> Ink {
            if field.isWater(g.x, g.y) { return inks.water }
            let h = max(field.height(g), 0)
            let e = 2.0
            let zs = frame.zScale
            let ax = (max(field.height(g + SIMD2(e, 0)), 0) - max(field.height(g - SIMD2(e, 0)), 0)) * zs / (2 * e)
            let ay = (max(field.height(g + SIMD2(0, e)), 0) - max(field.height(g - SIMD2(0, e)), 0)) * zs / (2 * e)
            let n = simd_normalize(SIMD3(-ax * 1.6, -ay * 1.6, 1))
            let lit = simd_dot(n, sun) - sun.z * 0.8 > 0
            if h > bands[3] { return lit ? inks.snowLit : inks.snowShade }
            let band = bands.prefix(3).filter { h > $0 }.count
            return lit ? inks.lit[band] : inks.shade[band]
        }
        func luminance(_ ink: Ink) -> Double {
            func lin(_ c: Float) -> Double { let c = Double(c); return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(ink.r) + 0.7152 * lin(ink.g) + 0.0722 * lin(ink.b)
        }
        // Where the clock sits, and where the signal and battery sit, in two rows.
        var samples: [Double] = []
        for row in [0.4, 0.7] {
            for i in 0..<7 {
                for side in [0.06, 0.62] {
                    let x = width * (side + 0.32 * Double(i) / 6)
                    guard let c = projection.coordinate(at: CGPoint(x: x, y: top * row)) else { continue }
                    samples.append(luminance(ink(at: LandGrid.point(c))))
                }
            }
        }
        guard samples.count > 4 else { return }
        // Black text gets (L + 0.05) / 0.05, white 1.05 / (L + 0.05). The ink that reads
        // better over most of the strip (its weakest fifth) wins.
        func reading(_ contrast: (Double) -> Double) -> Double {
            let sorted = samples.map(contrast).sorted()
            return sorted[sorted.count / 5]
        }
        let black = reading { ($0 + 0.05) / 0.05 }
        let white = reading { 1.05 / ($0 + 0.05) }
        let next: ColorScheme = black > white ? .light : .dark
        #if DEBUG
        MapStats.shared.note(String(format: "status ink %@ (black %.1f, white %.1f)", next == .light ? "dark" : "light", black, white))
        #endif
        if next != statusInk { statusInk = next }
    }

    /// Fetches what stands in view when the camera has left what was fetched last.
    private func refreshField() {
        guard model.dataState == .ready, cardsReady else { return }
        let span = controller.spanKilometres * 1000
        // The view is about twice as tall as it is wide; tilted, it sees further.
        let radius = span * (controller.pitch > 10 ? 1.6 : 1.15)
        let cell = span / 7
        let center = controller.center
        if let last = fieldRequest, last.lens == lens, last.cards == cards.map(\.id),
           Geo.distance(last.center, center) + radius < last.radius * 1.4,
           cell / last.cell < 1.5, last.cell / cell < 1.5 {
            return
        }
        // Ask a little wider than the view, so a short pan needs nothing new.
        let request = FieldRequest(lens: lens, center: center, radius: radius * 1.4, cell: cell, cards: cards.map(\.id))
        fieldRequest = request
        let input = searchInput
        let anchors = cards
        fieldTask?.cancel()
        fieldTask = Task {
            let markers = await MapSearch.field(
                input, center: request.center, radiusMeters: request.radius, cellMeters: request.cell,
                exclude: Set(request.cards), anchors: anchors
            )
            guard !Task.isCancelled, fieldRequest == request else { return }
            field = markers
        }
    }

    // MARK: - Selection and the camera

    private func select(_ id: String?) {
        guard id != selectedID else { return }
        selectingByCode = true
        withAnimation(Motion.adaptive(Motion.change, reduceMotion: reduceMotion)) { selectedID = id }
    }

    private func selectionChanged(_ id: String?) {
        if selectingByCode {
            selectingByCode = false
            return
        }
        guard let spot = cards.first(where: { $0.id == id }) else { return }
        Haptics.select()
        flyTo(spot.coordinate)
    }

    /// Flies to a place, keeping the span and the tilt, so it lands in the middle of the open
    /// land between the lens bar and the cards.
    private func flyTo(_ coordinate: Coordinate, spanKilometres: Double? = nil) {
        controller.fly(to: centred(coordinate), spanKilometres: spanKilometres)
    }

    /// The camera centre that puts `coordinate` mid-way down the open land, worked out on the
    /// current view (tilted or not) and carried over to the target.
    private func centred(_ coordinate: Coordinate) -> Coordinate {
        let size = screen.size
        guard size.width > 0, let frame = controller.frame(),
              let atCentre = frame.ground(CGPoint(x: size.width / 2, y: size.height / 2)),
              let atOpen = frame.ground(CGPoint(x: size.width / 2, y: screen.openLandMidY))
        else { return coordinate }
        return LandGrid.coordinate(LandGrid.point(coordinate) + atCentre - atOpen)
    }

    /// Frames him and the first few cards in the open land, at `pitch` or the current tilt.
    private func frameCards(pitch: Double? = nil, animated: Bool = true) {
        var points = cards.prefix(3).map(\.coordinate)
        if let origin = model.origin { points.append(origin) }
        guard !points.isEmpty else { return }
        // Keep it local: a far card should not pull the opening out to half the country.
        if let origin = model.origin {
            points = points.filter { Geo.distance(origin, $0) < 60_000 }
        }
        if points.count == 1 {
            controller.fly(to: centred(points[0]), spanKilometres: 20, pitch: pitch, animated: animated)
        } else {
            controller.fit(points, padding: screen.openLandPadding, pitch: pitch, minimumSpan: 14,
                           focus: model.origin, focusArea: screen.vanArea, animated: animated)
        }
    }

    /// The tilt the map opens at: Malin chose the 3D relief.
    static let tilt = 45.0

    private func tapped(_ location: CGPoint) {
        #if DEBUG
        MapStats.shared.note("tap at \(Int(location.x)),\(Int(location.y))")
        #endif
        guard let item = layout(controller.projection).hit(location) else { return }
        Haptics.select()
        if item.marker.isCluster {
            controller.fly(to: item.marker.coordinate, spanKilometres: controller.spanKilometres / 3)
            return
        }
        let spot = item.marker.spot
        if !cards.contains(where: { $0.id == spot.id }) {
            cards.insert(spot, at: 0)
            field.removeAll { $0.id == spot.id }
        }
        select(spot.id)
    }

    private func backToMe() {
        guard let origin = model.origin else { return }
        lookHere = nil
        flyTo(origin, spanKilometres: min(controller.spanKilometres, 40))
    }

    private func lookHereTapped() {
        Haptics.tap()
        lookHere = controller.center
    }

    /// The opening: from the whole country down to him and the first cards, landing tilted,
    /// once per launch. A launch argument that sets up the map jumps straight there.
    private func openIfReady() {
        guard !Self.opened, model.origin != nil, cardsReady, screen.size.width > 0 else { return }
        Self.opened = true
        updateLight()
        let options = LaunchOptions.current
        guard options.setsUpMap else {
            frameCards(pitch: Self.tilt)
            return
        }
        if let span = options.mapSpan, let origin = model.origin {
            controller.fly(to: origin, spanKilometres: span, pitch: options.mapPitch ?? Self.tilt, animated: false)
        } else {
            frameCards(pitch: Self.tilt, animated: false)
            if let pitch = options.mapPitch { controller.setView(pitch: pitch, animated: false) }
        }
    }

    // MARK: - Light

    /// The light over the middle of the map, now. Checked every few minutes and after each
    /// move; the land redraws only when the light has really changed.
    private func updateLight() {
        let next = LandLight(at: controller.center, date: AppClock.now)
        let now = controller.light
        if next.mood != now.mood || abs(next.sunAltitude - now.sunAltitude) > 1.5 || abs(next.sunAzimuth - now.sunAzimuth) > 3 {
            controller.light = next
        }
        if next.mood != cardLight.mood { cardLight = next }
        let dark = next.mood == .night || next.mood == .dusk
        if dark != lamps { lamps = dark }
    }

    private func keepLight() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(300))
            updateLight()
        }
    }
}

// MARK: - Pieces that read the camera

/// Watches the camera without making the screen read it: reports, a moment after the last
/// move, that it has settled.
private struct CameraWatcher: View {
    let controller: LandMapController
    let onSettle: () -> Void
    @State private var settle: Task<Void, Never>?

    var body: some View {
        Color.clear
            .onChange(of: controller.camera) {
                #if DEBUG
                MapStats.shared.cameraFrame()
                #endif
                settle?.cancel()
                settle = Task {
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled else { return }
                    onSettle()
                }
            }
    }
}

/// North: the needle turns with the map; tapping turns the map back to north and lays it
/// flat. Only there while the map is turned or tilted.
private struct CompassButton: View {
    let controller: LandMapController
    let action: () -> Void

    var body: some View {
        let bearing = controller.bearing
        let turned = min(bearing, 360 - bearing) > 1 || controller.pitch > 1
        RoundButton("North", systemImage: "location.north.line.fill", rotation: -bearing, action: action)
            .accessibilityHint("Turns the map to face north and lays it flat")
            .opacity(turned ? 1 : 0)
            .allowsHitTesting(turned)
            .accessibilityHidden(!turned)
            .animation(Motion.exit, value: turned)
    }
}

/// "Look here" appears when the map has moved away from where the cards were ranked from.
private struct LookHereButton: View {
    let controller: LandMapController
    let from: Coordinate?
    /// Off until the opening flight has landed.
    let isActive: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let away = isActive && from.map { Geo.distance($0, controller.center) > max(3_000, controller.spanKilometres * 450) } ?? true
        Button(action: action) {
            Label("Look here", systemImage: "scope")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.keyInk)
                .padding(.horizontal, Space.md)
                .frame(minHeight: HitTarget.minimum)
                .background(Color.paper, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Shows the best places around the middle of the map")
        .opacity(away ? 1 : 0)
        .scaleEffect(away || reduceMotion ? 1 : 0.9)
        .allowsHitTesting(away)
        .accessibilityHidden(!away)
        .animation(away ? Motion.enter : Motion.exit, value: away)
        .artTypeLimit()
    }
}

// MARK: - Geometry

/// The screen in full-screen points (the land's own space), and where the chrome sits on it.
private struct ScreenFrame: Equatable {
    var size: CGSize = .zero
    var insets = EdgeInsets()

    static let lensTop: CGFloat = 4
    static let lensHeight: CGFloat = HitTarget.minimum
    static let cardsBottom: CGFloat = Space.sm
    static let cardGap: CGFloat = 10
    /// The card is this much narrower than the screen: both margins, and the next card peeks.
    static let cardInset: CGFloat = Space.screen * 2 + 16

    init() {}

    init(_ geo: GeometryProxy) {
        insets = geo.safeAreaInsets
        size = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                      height: geo.size.height + insets.top + insets.bottom)
    }

    var lensBottom: CGFloat { insets.top + Self.lensTop + Self.lensHeight }
    var cardsTop: CGFloat { size.height - insets.bottom - Self.cardsBottom - PlaceCard.height }
    var buttonsBottom: CGFloat { lensBottom + Space.sm + 46 * 2 + Space.xs }

    /// The middle of the land left open between the lens bar and the cards.
    var openLandMidY: CGFloat { (lensBottom + cardsTop) / 2 }

    var openLandPadding: EdgeInsets {
        EdgeInsets(top: lensBottom + 40, leading: 48, bottom: size.height - cardsTop + 40, trailing: 72)
    }

    /// Where the opening keeps him: well in from both sides, below the lens bar and the
    /// buttons, above "Look here" and the cards.
    var vanArea: CGRect {
        let top = max(lensBottom + 60, buttonsBottom + 24)
        let bottom = cardsTop - HitTarget.minimum - 40
        return CGRect(x: size.width * 0.18, y: top, width: size.width * 0.64, height: max(bottom - top, 1))
    }

    /// Where names on the land must not go.
    var keepOut: [CGRect] {
        guard size.width > 0 else { return [] }
        let lookHereTop = cardsTop - Space.sm - HitTarget.minimum
        return [
            CGRect(x: 0, y: 0, width: size.width, height: lensBottom + 4),
            CGRect(x: size.width - Space.screen - 50, y: lensBottom, width: Space.screen + 50, height: buttonsBottom - lensBottom + 4),
            CGRect(x: size.width / 2 - 70, y: lookHereTop - 4, width: 140, height: HitTarget.minimum + 8),
            CGRect(x: 0, y: cardsTop - 4, width: size.width, height: size.height - cardsTop + 4),
        ]
    }
}

#if DEBUG
/// `-sallyMapStats`: counts camera frames and marker layouts, and what the layouts cost, and
/// prints a line for each second in which anything happened. Silent while the map is still.
@MainActor
final class MapStats {
    static let shared = MapStats()
    private let enabled = LaunchOptions.current.mapStats
    private var frames = 0
    private var layouts = 0
    private var total = 0.0
    private var worst = 0.0
    private var scheduled = false

    func note(_ text: String) {
        guard enabled else { return }
        print("SALLY_MAP \(text)")
    }

    func cameraFrame() {
        guard enabled else { return }
        frames += 1
        schedule()
    }

    func layout(seconds: Double) {
        guard enabled else { return }
        layouts += 1
        total += seconds
        worst = max(worst, seconds)
        schedule()
    }

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            print(String(format: "SALLY_MAP camera frames %d, marker layouts %d, layout avg %.2f ms, max %.2f ms",
                         frames, layouts, layouts > 0 ? total / Double(layouts) * 1000 : 0, worst * 1000))
            frames = 0
            layouts = 0
            total = 0
            worst = 0
            scheduled = false
        }
    }
}
#endif

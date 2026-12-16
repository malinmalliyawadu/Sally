import CarPlay
import Observation
import SallyCore

/// Runs Sally on the car's screen for one connection: builds the tab bar, keeps every list
/// current as the van moves, and hands off to Maps.
///
/// ```
/// Tab bar (root)
/// ├─ Today   the four answers, the day's ideas, Tonight ──┐
/// │            ├─ Tonight's light ── Sleep list ──────────┤
/// │            └─ Power, with bars ── the gym or a powered site ┤
/// ├─ Map     Today on the system map ─────────────────────┤
/// ├─ Saved   saved places within 50 km, nearest first    │
/// └─ Find    the eight categories ── category list ───────┤
///            things to see by kind ── that kind's list ───┤
///                                                         └─ choose a place:
///                                                            directions start in Maps, and
///                                                            its details wait behind Maps
/// ```
/// The Map tab is a point-of-interest template, the only map the fueling category allows: the
/// system's map with Today's places on it, around the van, or around where Malin has moved
/// the map (`CarPlayMapContent.anchor`).
///
/// The fueling category allows three templates deep including the root, so the deepest
/// path (Find, a list, a place) fits exactly; `maximumDepth` guards it anyway.
///
/// Today's ideas are the phone's: the shared `DayPlanner`, brought up to date here with the
/// same inputs Today uses, since the car can run with no phone screen at all.
///
/// Live updates: the coordinator reads a `CarPlayInput` snapshot inside
/// `withObservationTracking`, so any change the snapshot depends on (answers recomputed
/// after the van moves 250 m, new ideas, a place saved on the phone, location permission,
/// the data finishing loading) schedules one coalesced refresh. A 30 second tick keeps times current
/// ("Closes in 25 min", "Dark in 1 h 38 min"). Lists update their rows in place (see
/// `CarPlayListRenderer`), so nothing flickers.
@MainActor
final class CarPlayCoordinator {
    /// Templates deep, including the root (CarPlay Developer Guide, fueling apps).
    static let maximumDepth = 3
    /// How often time-based words refresh with no other change.
    static let tick: Duration = .seconds(30)

    private let interfaceController: CPInterfaceController
    private let scene: CPTemplateApplicationScene
    private let model: AppModel
    private let store: UserStore
    private let artwork: CarPlayArtworkRenderer

    private let planner: DayPlanner
    private let trip: TripLog
    /// The list tabs; the Map tab is `map`.
    private var tabs: [(tab: CarPlayTab, renderer: CarPlayListRenderer)] = []
    private var map: CarPlayMapRenderer?
    /// Where Malin has moved the map, away from the van. Nil while the pins follow the van.
    private var mapAnchor: Coordinate?
    /// What stands around the anchor, the key it was worked out for, and the key of the one
    /// being worked out.
    private var mapAround: (key: AroundKey, around: CarPlayInput.Map.Around)?
    private var mapAroundPending: AroundKey?
    /// Lists pushed from Find or Tonight, while they are on screen.
    private var pushedLists: [(list: PushedList, renderer: CarPlayListRenderer)] = []
    /// The details screen, while it is on screen.
    private var details: (destination: CarPlayDestination, template: CPInformationTemplate, content: CarPlayDetails)?
    private let power: VanPower

    /// A list pushed over a tab.
    private enum PushedList: Hashable {
        case category(PlaceCategory)
        case sights(PlaceKind)
        /// The van's power. While it shows, `VanPower` listens eagerly.
        case power

        var title: String {
            switch self {
            case .category(let category): category.title
            case .sights(let kind): kind.pluralName
            case .power: CarPlayContent.powerTitle
            }
        }
    }

    /// What the map's pins around the anchor were ranked for: a new one ranks again.
    private struct AroundKey: Hashable {
        /// Rounded to about 250 m, as the phone's map does.
        let center: Coordinate
        let profile: TravelProfile
        let catalogCount: Int
    }

    /// Things to see by kind for Find, the key they were worked out for, and the key of the
    /// ones being worked out.
    private var sights: (key: CarPlaySights.Key, kinds: [CarPlayInput.Sights])?
    private var sightsPending: CarPlaySights.Key?
    /// Place ids with a bundled photo, read once.
    private lazy var bundledPhotoIDs = Set(PhotoCatalog.shared.photos.map(\.placeID))

    /// Place ids with a photo: bundled, or Google's once it has said it has one. Observed, so a
    /// row becomes a photo when Google answers.
    private var photoIDs: Set<String> {
        bundledPhotoIDs.union(PlacePictures.shared.google.compactMap { $0.value.isEmpty ? nil : $0.key })
    }

    private var refreshScheduled = false
    private var tickTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?

    init(
        interfaceController: CPInterfaceController, scene: CPTemplateApplicationScene,
        model: AppModel = .shared, store: UserStore = .shared, planner: DayPlanner = .shared, trip: TripLog = .shared,
        power: VanPower = .shared
    ) {
        self.power = power
        self.interfaceController = interfaceController
        self.scene = scene
        self.model = model
        self.store = store
        self.planner = planner
        self.trip = trip
        artwork = CarPlayArtworkRenderer(
            size: CPListItem.maximumImageSize,
            scale: interfaceController.carTraitCollection.displayScale
        )
        artwork.photoDidLoad = { [weak self] in self?.refreshPhotos() }
    }

    // MARK: Lifecycle

    func connect() {
        var templates: [CPTemplate] = []
        for tab in CarPlayTab.shown(maximum: CPTabBarTemplate.maximumTabCount) {
            if tab == .map {
                let map = makeMap()
                self.map = map
                templates.append(map.template)
            } else {
                let renderer = makeRootTemplate(for: tab)
                tabs.append((tab, renderer))
                templates.append(renderer.template)
            }
        }
        let tabBar = CPTabBarTemplate(templates: templates)
        refresh()
        interfaceController.setRootTemplate(tabBar, animated: false, completion: nil)

        // The car can launch Sally with no phone scene at all, so start the model here too.
        // Both calls are safe to repeat: `start()` runs once per process, and the location
        // provider resumes updates after a disconnect.
        model.location.start()
        startTask = Task { [model] in await model.start() }
        // The van is the car: hear the solar controller and ask after the River while it shows.
        power.activate(.car)
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tick)
                self?.refresh()
            }
        }
    }

    func disconnect() {
        tickTask?.cancel()
        startTask?.cancel()
        tickTask = nil
        startTask = nil
        tabs = []
        map = nil
        mapAnchor = nil
        mapAround = nil
        mapAroundPending = nil
        if pushedLists.contains(where: { $0.list == .power }) { power.unwatch() }
        pushedLists = []
        details = nil
        power.deactivate(.car)
    }

    private func makeRootTemplate(for tab: CarPlayTab) -> CarPlayListRenderer {
        let renderer = CarPlayListRenderer(title: tab.title, artwork: artwork) { [weak self] in self?.perform($0) }
        renderer.template.tabTitle = tab.title
        renderer.template.tabImage = UIImage(systemName: tab.symbol)
        return renderer
    }

    private func makeMap() -> CarPlayMapRenderer {
        let map = CarPlayMapRenderer(scale: interfaceController.carTraitCollection.displayScale) { [weak self] in
            self?.perform($0)
        }
        map.template.tabTitle = CarPlayTab.map.title
        map.template.tabImage = UIImage(systemName: CarPlayTab.map.symbol)
        map.mapDidMove = { [weak self] in self?.mapMoved(to: $0) }
        return map
    }

    /// The one place that says what each tab shows.
    private func content(for tab: CarPlayTab, _ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        switch tab {
        case .today: CarPlayContent.today(input, limits: limits)
        case .saved: CarPlayContent.saved(input, limits: limits)
        case .find: CarPlayContent.find(input, limits: limits)
        case .map: preconditionFailure("The Map tab is a point-of-interest template, drawn by CarPlayMapRenderer")
        }
    }

    private func content(for list: PushedList, _ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        switch list {
        case .category(let category): CarPlayContent.category(category, input, limits: limits)
        case .sights(let kind): CarPlayContent.sights(kind, input, limits: limits)
        case .power: CarPlayContent.power(input, limits: limits)
        }
    }

    // MARK: Refresh

    private var limits: CarPlayLimits {
        CarPlayLimits(maxItems: Int(CPListTemplate.maximumItemCount), maxSections: Int(CPListTemplate.maximumSectionCount))
    }

    /// Rebuilds every visible list from a fresh snapshot and watches what it read.
    private func refresh() {
        refreshScheduled = false
        let input = withObservationTracking {
            makeInput(now: AppClock.now)
        } onChange: { [weak self] in
            Task { @MainActor in self?.scheduleRefresh() }
        }
        render(input)
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in self?.refresh() }
    }

    private func render(_ input: CarPlayInput) {
        let limits = limits
        for (tab, renderer) in tabs {
            renderer.show(content(for: tab, input, limits: limits))
        }
        map?.show(CarPlayMapContent.map(input))

        let onScreen = Set(interfaceController.templates.map(ObjectIdentifier.init))
        let gone = pushedLists.filter { !onScreen.contains(ObjectIdentifier($0.renderer.template)) }
        if gone.contains(where: { $0.list == .power }) { power.unwatch() }
        pushedLists.removeAll { !onScreen.contains(ObjectIdentifier($0.renderer.template)) }
        for (list, renderer) in pushedLists {
            renderer.show(content(for: list, input, limits: limits))
        }

        if let details, onScreen.contains(ObjectIdentifier(details.template)) {
            let content = detailsContent(details.destination, input: input)
            if content != details.content {
                details.template.items = Self.informationItems(content)
                self.details?.content = content
            }
        } else {
            details = nil
        }
    }

    /// A photo has decoded: every list showing it swaps it in for the spot.
    private func refreshPhotos() {
        for (_, renderer) in tabs { renderer.refreshPhotos() }
        for (_, renderer) in pushedLists { renderer.refreshPhotos() }
    }

    /// Copies what CarPlay needs out of the model. Everything read here is observed.
    private func makeInput(now: Date) -> CarPlayInput {
        let status: CarPlayInput.Status
        if model.dataState == .unavailable {
            status = .dataMissing
        } else if model.origin == nil {
            status = Self.locationStatus(model.location)
        } else if model.dataState == .loading || !model.hasAnswers {
            status = .readingData
        } else {
            status = .ready
        }

        var input = CarPlayInput(status: status, now: now, origin: model.origin, photoIDs: photoIDs, profile: model.profile)
        guard status == .ready, let origin = model.origin else { return input }

        if case .town(let town) = model.originSource {
            input.area = .planning(town.name)
        } else if model.location.isLastKnown {
            input.area = model.nearestTownName.map(CarPlayInput.Area.lastKnown)
        } else {
            input.area = model.nearestTownName.map(CarPlayInput.Area.near)
        }
        input.answers = Dictionary(uniqueKeysWithValues: Essential.allCases.map { ($0, model.answers(for: $0)) })
        input.topUps = Dictionary(uniqueKeysWithValues: TopUp.allCases.map { ($0, model.nearby($0)) })
        input.sun = Sun.times(on: now, at: origin)
        if power.isSetUp {
            let topUps = model.powerTopUps()
            input.power = CarPlayInput.Power(
                outlook: power.outlook(now: now), ratedWatts: power.array.ratedWatts, gym: topUps.gym, site: topUps.site
            )
        }
        input.ideas = ideas(origin: origin, now: now)
        input.sights = sights(origin: origin)
        if map != nil {
            input.map = mapInput()
        }
        // Ask Google, for free, which of the sights in the car's lists it has photos of.
        for place in (input.sights ?? []).flatMap({ $0.hits.prefix(CarPlayLimits.drivingCap).map(\.place) }) + input.ideas.places.values {
            PlacePictures.shared.prefetch(place)
        }

        let radius = SavedScope.nearbyRadius
        input.saved.radius = radius
        input.saved.hits = model.savedNearest(in: store, within: radius, limit: CarPlayLimits.drivingCap)
        if input.saved.hits.isEmpty {
            input.saved.nearestBeyond = model.savedNearest(in: store, limit: 1).first?.distanceMeters
        }
        return input
    }

    /// Today's ideas, the ones the phone's posters show, with the places, saved things and
    /// drive times they name. Brings the shared planner up to date first, with exactly the
    /// inputs Today gives it; it does nothing when none of them changed.
    private func ideas(origin: Coordinate, now: Date) -> CarPlayInput.Ideas {
        let model = model, store = store
        planner.update(model: model, store: store, trip: trip, origin: origin, now: now)
        var ideas = CarPlayInput.Ideas(ideas: Array(planner.ideas.prefix(CarPlayContent.maximumIdeas)))
        let named = ideas.ideas.flatMap { idea in
            [(idea.hero.placeID, idea.hero.savedID)] + idea.steps.map { ($0.placeID, $0.savedID) }
        }
        for id in named.compactMap(\.0) where ideas.places[id] == nil {
            ideas.places[id] = model.place(id: id)
        }
        let savedIDs = Set(named.compactMap(\.1))
        if !savedIDs.isEmpty {
            for item in model.savedItems(in: store) where savedIDs.contains(item.id) {
                ideas.saved[item.id] = item
            }
        }
        for idea in ideas.ideas {
            guard let id = idea.hero.placeID, let place = ideas.places[id] else { continue }
            let hit = PlaceHit(place: place, distanceMeters: Geo.distance(origin, place.coordinate))
            let time = model.eta.driveTime(to: hit, from: origin)
            if !time.isApproximate { ideas.driveMinutes[id] = time.minutes }
        }
        return ideas
    }

    /// Things to see by kind near here. Returns the last ones while fresh ones are worked
    /// out, and refreshes the lists when they land.
    private func sights(origin: Coordinate) -> [CarPlayInput.Sights]? {
        let catalog = model.catalog
        let key = CarPlaySights.Key(origin: origin, catalogCount: catalog.places.count)
        guard sights?.key != key, sightsPending != key else { return sights?.kinds }
        sightsPending = key
        Task { [weak self] in
            let kinds = await CarPlaySights.make(catalog: catalog, origin: origin)
            guard let self, self.sightsPending == key else { return }
            self.sights = (key, kinds)
            self.sightsPending = nil
            self.scheduleRefresh()
        }
        return sights?.kinds
    }

    /// Where the map was moved to and what stands around it. Returns what stood around the
    /// last place while the new one is worked out, and refreshes the map when it lands.
    private func mapInput() -> CarPlayInput.Map {
        var map = CarPlayInput.Map()
        guard let mapAnchor else { return map }
        map.anchor = .init(coordinate: mapAnchor, town: model.gazetteer.nearest(to: mapAnchor)?.town.name)
        map.around = mapAround?.around

        let catalog = model.catalog, profile = model.profile
        let key = AroundKey(
            center: Coordinate(lat: (mapAnchor.lat * 400).rounded() / 400, lon: (mapAnchor.lon * 400).rounded() / 400),
            profile: profile, catalogCount: catalog.places.count
        )
        guard mapAround?.key != key, mapAroundPending != key else { return map }
        mapAroundPending = key
        Task { [weak self] in
            let around = await CarPlayMapContent.around(center: mapAnchor, catalog: catalog, profile: profile)
            guard let self, self.mapAroundPending == key else { return }
            self.mapAround = (key, around)
            self.mapAroundPending = nil
            self.scheduleRefresh()
        }
        return map
    }

    /// The map was moved, by Malin or by the template framing new pins: the pins follow the
    /// van while it is in view, and rank from the middle of the map once it is not.
    private func mapMoved(to region: CarPlayMapRegion) {
        guard let map else { return }
        let anchor = CarPlayMapContent.anchor(
            after: region, current: mapAnchor, pins: map.pins.map(\.coordinate), van: model.origin
        )
        guard anchor != mapAnchor else { return }
        mapAnchor = anchor
        scheduleRefresh()
    }

    /// Why there is no origin yet, in CarPlay's terms. A saved "planning around" town or a
    /// last known position gives an origin, so this only runs when there is neither.
    static func locationStatus(_ location: LocationProvider) -> CarPlayInput.Status {
        CarPlayInput.Status.waiting(
            isBlocked: location.isBlocked,
            awaitingPermission: location.state == .awaitingPermission || location.state == .idle,
            waitedLong: location.waitedLong
        )
    }

    // MARK: Actions

    private func perform(_ action: CarPlayAction) {
        switch action {
        case .none:
            break
        case .category(let category):
            push(.category(category))
        case .sights(let kind):
            push(.sights(kind))
        case .go(let destination):
            go(to: destination)
        case .power:
            push(.power)
        }
    }

    private var canPush: Bool { interfaceController.templates.count < Self.maximumDepth }

    private func push(_ list: PushedList) {
        guard canPush else { return }
        let renderer = CarPlayListRenderer(title: list.title, artwork: artwork) { [weak self] in self?.perform($0) }
        renderer.show(content(for: list, makeInput(now: AppClock.now), limits: limits))
        pushedLists.append((list, renderer))
        if list == .power { power.watch() }
        interfaceController.pushTemplate(renderer.template, animated: true, completion: nil)
    }

    /// Fewest taps: choosing a place starts directions straight away. Its details are
    /// pushed first, so when Malin comes back to Sally they are waiting, with a Directions
    /// button to start again. Where there is no room to push, directions still start.
    private func go(to destination: CarPlayDestination) {
        if canPush {
            let content = detailsContent(destination, input: makeInput(now: AppClock.now))
            let template = CPInformationTemplate(
                title: content.title, layout: .leading, items: Self.informationItems(content),
                actions: directionsButtons(for: destination, content: content)
            )
            details = (destination, template, content)
            interfaceController.pushTemplate(template, animated: false, completion: nil)
        }
        openDirections(to: destination)
    }

    private func directionsButtons(for destination: CarPlayDestination, content: CarPlayDetails) -> [CPTextButton] {
        guard content.canGo else { return [] }
        return [CPTextButton(title: CarPlayDetails.directionsTitle, textStyle: .confirm) { [weak self] _ in
            self?.openDirections(to: destination)
        }]
    }

    /// Opens the preferred maps app on the car's screen, straight into the routes. Google
    /// Maps and Waze are used when chosen in Settings and installed; otherwise Apple Maps.
    private func openDirections(to destination: CarPlayDestination) {
        Directions.open(destination, from: scene, in: Directions.installed(model.preferences.mapsApp))
    }

    // MARK: Details

    private func detailsContent(_ destination: CarPlayDestination, input: CarPlayInput) -> CarPlayDetails {
        var note: String?
        var logged: (centsPerLitre: Double, loggedAt: Date)?
        if let place = destination.place {
            if case .place = destination { note = store.savedPlace(place.id)?.note }
            if place.kind == .fuel, let log = store.latestDieselPrice(at: place.id) {
                logged = (log.centsPerLitre, log.loggedAt)
            }
        }
        return CarPlayContent.details(destination, origin: input.origin, now: input.now, savedNote: note, loggedDiesel: logged)
    }

    private static func informationItems(_ content: CarPlayDetails) -> [CPInformationItem] {
        content.rows.map { CPInformationItem(title: $0.title, detail: $0.detail) }
    }
}

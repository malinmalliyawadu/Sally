import CarPlay
import Observation
import SallyCore

/// Runs Sally on the car's screen for one connection: builds the tab bar, keeps every list
/// current as the van moves, and hands off to Maps.
///
/// ```
/// Tab bar (root)
/// ├─ Now     the four answers, then Tonight ──────────────┐
/// ├─ Saved   saved places within 50 km, nearest first    │
/// └─ Find    the eight categories ── category list ───────┤
///                                                         └─ choose a place:
///                                                            directions start in Maps, and
///                                                            its details wait behind Maps
/// ```
/// The fueling category allows three templates deep including the root, so the deepest
/// path (Find, a category, a place) fits exactly; `maximumDepth` guards it anyway.
///
/// Live updates: the coordinator reads a `CarPlayInput` snapshot inside
/// `withObservationTracking`, so any change the snapshot depends on (answers recomputed
/// after the van moves 250 m, a place saved on the phone, location permission, the data
/// finishing loading) schedules one coalesced refresh. A 30 second tick keeps times current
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

    private var tabs: [(tab: CarPlayTab, renderer: CarPlayListRenderer)] = []
    /// Category lists pushed from Find or Tonight, while they are on screen.
    private var categoryLists: [(category: PlaceCategory, renderer: CarPlayListRenderer)] = []
    /// The details screen, while it is on screen.
    private var details: (destination: CarPlayDestination, template: CPInformationTemplate, content: CarPlayDetails)?

    /// Discover's picks, worked out off the main thread by the same `DiscoverSnapshot` the
    /// phone's Discover tab uses, and the key of the one being worked out.
    private var discover: DiscoverSnapshot?
    private var discoverPending: DiscoverSnapshot.Key?

    private var refreshScheduled = false
    private var tickTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?

    init(
        interfaceController: CPInterfaceController, scene: CPTemplateApplicationScene,
        model: AppModel = .shared, store: UserStore = .shared
    ) {
        self.interfaceController = interfaceController
        self.scene = scene
        self.model = model
        self.store = store
        artwork = CarPlayArtworkRenderer(
            size: CPListItem.maximumImageSize,
            scale: interfaceController.carTraitCollection.displayScale
        )
    }

    // MARK: Lifecycle

    func connect() {
        tabs = CarPlayTab.shown(maximum: CPTabBarTemplate.maximumTabCount).map { tab in
            (tab, makeRootTemplate(for: tab))
        }
        let tabBar = CPTabBarTemplate(templates: tabs.map(\.renderer.template))
        refresh()
        interfaceController.setRootTemplate(tabBar, animated: false, completion: nil)

        // The car can launch Sally with no phone scene at all, so start the model here too.
        // Both calls are safe to repeat: `start()` runs once per process, and the location
        // provider resumes updates after a disconnect.
        model.location.start()
        startTask = Task { [model] in await model.start() }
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
        categoryLists = []
        details = nil
    }

    private func makeRootTemplate(for tab: CarPlayTab) -> CarPlayListRenderer {
        let renderer = CarPlayListRenderer(title: tab.title, artwork: artwork) { [weak self] in self?.perform($0) }
        renderer.template.tabTitle = tab.title
        renderer.template.tabImage = UIImage(systemName: tab.symbol)
        return renderer
    }

    /// The one place that says what each tab shows. Add Discover here.
    private func content(for tab: CarPlayTab, _ input: CarPlayInput, limits: CarPlayLimits) -> CarPlayList {
        switch tab {
        case .now: CarPlayContent.now(input, limits: limits)
        case .discover: CarPlayContent.discover(input, limits: limits)
        case .saved: CarPlayContent.saved(input, limits: limits)
        case .find: CarPlayContent.find(input, limits: limits)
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

        let onScreen = Set(interfaceController.templates.map(ObjectIdentifier.init))
        categoryLists.removeAll { !onScreen.contains(ObjectIdentifier($0.renderer.template)) }
        for (category, renderer) in categoryLists {
            renderer.show(CarPlayContent.category(category, input, limits: limits))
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

        var input = CarPlayInput(status: status, now: now, origin: model.origin, profile: model.profile)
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
        if let discover = discoverSnapshot(origin: origin, now: now) {
            input.discover = CarPlayInput.Discover(snapshot: discover)
        }

        let radius = SavedScope.nearbyRadius
        input.saved.radius = radius
        input.saved.hits = model.savedNearest(in: store, within: radius, limit: CarPlayLimits.drivingCap)
        if input.saved.hits.isEmpty {
            input.saved.nearestBeyond = model.savedNearest(in: store, limit: 1).first?.distanceMeters
        }
        return input
    }

    /// The Discover snapshot for here and now, the one the phone's Discover tab would show
    /// at its default reach. Returns the last one while a fresh one is worked out, and
    /// refreshes the lists when it lands.
    private func discoverSnapshot(origin: Coordinate, now: Date) -> DiscoverSnapshot? {
        let key = DiscoverSnapshot.Key(origin: origin, reach: .around, now: now, savedRevision: store.revision)
        guard discover?.key != key, discoverPending != key else { return discover }
        discoverPending = key
        let saved = model.savedNearest(in: store, within: DiscoverReach.further.radiusMeters)
            .filter { $0.item.place == nil || $0.item.place?.kind.isDiscovery == true }
        let catalog = model.catalog
        Task { [weak self] in
            let snapshot = await DiscoverSnapshot.make(
                key: key, catalog: catalog, origin: origin, reach: .around, now: now, saved: saved
            )
            guard let self, self.discoverPending == key else { return }
            self.discover = snapshot
            self.discoverPending = nil
            self.scheduleRefresh()
        }
        return discover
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
            showCategory(category)
        case .go(let destination):
            go(to: destination)
        }
    }

    private var canPush: Bool { interfaceController.templates.count < Self.maximumDepth }

    private func showCategory(_ category: PlaceCategory) {
        guard canPush else { return }
        let renderer = CarPlayListRenderer(title: category.title, artwork: artwork) { [weak self] in self?.perform($0) }
        renderer.show(CarPlayContent.category(category, makeInput(now: AppClock.now), limits: limits))
        categoryLists.append((category, renderer))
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

import Foundation
import Observation
import SallyCore

/// The top-ups that ride along with the four essentials.
nonisolated enum TopUp: String, CaseIterable, Identifiable, Sendable {
    case toilet
    case water
    case dumpStation
    case shower

    var id: String { rawValue }

    var kind: PlaceKind {
        switch self {
        case .toilet: .toilet
        case .water: .water
        case .dumpStation: .dumpStation
        case .shower: .shower
        }
    }

    var title: String { kind.displayName }
}

/// Where the dashboard is measuring from.
nonisolated enum OriginSource: Equatable, Sendable {
    /// Following the device's location.
    case live
    /// Planning around a chosen town.
    case town(Town)
}

/// App-wide state: the bundled dataset, where Sally is, and the ranked answers from there.
///
/// One shared instance serves the phone and CarPlay scenes. The dataset loads off the main
/// thread at launch; answers are recomputed off the main thread when the origin moves more
/// than `recomputeDistance` or the travel profile changes, never on every GPS tick.
///
/// Read `answers(for:)`, `best(for:)` and `nearest(_:)` from views; they are cheap lookups
/// into the last computed snapshot.
@Observable
final class AppModel {
    enum DataState: Equatable {
        case loading
        case ready
        /// The bundled files are missing or unreadable. The UI says so plainly.
        case unavailable
    }

    static let shared = AppModel()

    /// Metres the origin must move before answers are recomputed.
    static let recomputeDistance: Double = 250

    let location: LocationProvider
    let preferences: Preferences
    let eta: ETAService
    let weather: WeatherService

    private(set) var dataState: DataState = .loading
    private(set) var catalog: PlaceCatalog = .empty
    private(set) var gazetteer: TownGazetteer = .empty
    @ObservationIgnored private var placesByID: [String: Place] = [:]

    private(set) var originSource: OriginSource = .live
    /// The coordinate answers are measured from: the live fix, or the chosen town.
    private(set) var origin: Coordinate?
    /// "Taupō", for "Near Taupō". Nil until there is an origin and a gazetteer.
    private(set) var nearestTownName: String?
    /// Distance from the origin to `nearestTownName`.
    private(set) var nearestTownDistance: Double?

    private(set) var snapshot = AnswerSnapshot.empty
    /// True once answers have been computed for the current origin at least once.
    private(set) var hasAnswers = false

    /// Set once the Now board has played its first-appearance moment.
    var introPlayed = false

    /// The latest request for the root tab bar to show a tab ("See them" after an import,
    /// planning around a town from Search). `RootView` switches to it; a screen that
    /// presents sheets closes them when a request arrives. Ask with `show(_:route:)`.
    private(set) var tabRequest: TabRequest?

    /// Asks the root tab bar to show `tab`, closing any sheet over the current tab. A
    /// `route` for Search opens that screen in its stack, for example `.saved`.
    func show(_ tab: AppTab, route: SearchRoute? = nil) {
        tabRequest = TabRequest(tab: tab, route: route)
    }

    private var lastComputedOrigin: Coordinate?
    private var lastComputedProfile: TravelProfile?
    private var computeTask: Task<Void, Never>?
    private var started = false

    init(
        location: LocationProvider = .shared, preferences: Preferences = .shared,
        eta: ETAService = .shared, weather: WeatherService = .shared
    ) {
        self.location = location
        self.preferences = preferences
        self.eta = eta
        self.weather = weather
    }

    var profile: TravelProfile {
        get { preferences.profile }
        set {
            preferences.profile = newValue
            recompute(force: true)
        }
    }

    // MARK: Lifecycle

    /// Loads the dataset and starts following location. Call once at launch; later calls
    /// are ignored.
    func start() async {
        guard !started else { return }
        started = true
        location.start()
        if let coordinate = location.coordinate { origin = coordinate }
        let loadStarted = Date()
        async let loaded = Self.loadBundledData()
        Task { [weak self] in
            guard let self else { return }
            for await coordinate in location.updates() {
                self.liveLocationChanged(coordinate)
            }
        }
        let (catalog, gazetteer) = await loaded
        self.catalog = catalog ?? .empty
        self.gazetteer = gazetteer ?? .empty
        placesByID = Dictionary(self.catalog.places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        dataState = catalog == nil ? .unavailable : .ready
        recompute(force: true)
        #if DEBUG
        if LaunchOptions.current.measureLaunch { LaunchMetrics.report(places: self.catalog.places.count, loadSeconds: Date().timeIntervalSince(loadStarted)) }
        if LaunchOptions.current.clearPins { await UserStore.shared.removeAllPins() }
        #endif
        // Pinpoints imported Google Maps pins in the background when there is signal.
        PinRefiner.shared.start()
    }

    // MARK: Origin

    /// Plan around a town instead of the live location.
    func planAround(_ town: Town) {
        originSource = .town(town)
        setOrigin(town.coordinate)
    }

    /// Go back to following the device.
    func useLiveLocation() {
        originSource = .live
        location.start()
        if let coordinate = location.coordinate {
            setOrigin(coordinate)
        } else {
            origin = nil
            nearestTownName = nil
            nearestTownDistance = nil
        }
    }

    var isPlanningAhead: Bool {
        if case .town = originSource { return true }
        return false
    }

    private func liveLocationChanged(_ coordinate: Coordinate) {
        guard originSource == .live else { return }
        setOrigin(coordinate)
    }

    private func setOrigin(_ coordinate: Coordinate) {
        origin = coordinate
        recompute(force: false)
    }

    // MARK: Answers

    /// Ranked answers for one essential, best first. Empty until computed.
    func answers(for essential: Essential) -> [PlaceHit] {
        snapshot.answers[essential] ?? []
    }

    /// The best usable answer for an essential. Never limited by distance, so remote places
    /// still show the nearest one with its real distance.
    func best(for essential: Essential) -> PlaceHit? {
        answers(for: essential).first
    }

    /// Nearest place for a top-up.
    func nearest(_ topUp: TopUp) -> PlaceHit? {
        snapshot.topUps[topUp]?.first
    }

    /// The nearest few places for a top-up, nearest first.
    func nearby(_ topUp: TopUp) -> [PlaceHit] {
        snapshot.topUps[topUp] ?? []
    }

    /// A place from the bundled dataset by its stable id, for saved places and logs.
    func place(id: String) -> Place? {
        placesByID[id]
    }

    /// Hits for the given place ids from the current origin, nearest first. Ids no longer in
    /// the dataset are skipped.
    func hits(for ids: [String]) -> [PlaceHit] {
        guard let origin else { return [] }
        return ids.compactMap { place(id: $0) }
            .map { PlaceHit(place: $0, distanceMeters: Geo.distance(origin, $0.coordinate)) }
            .sorted { $0.distanceMeters < $1.distanceMeters }
    }

    /// Forces answers to be worked out again from the current origin.
    func refresh() {
        recompute(force: true)
    }

    private func recompute(force: Bool) {
        guard dataState == .ready, let origin else { return }
        if let lastComputedOrigin, !force,
           lastComputedProfile == profile,
           Geo.distance(lastComputedOrigin, origin) < Self.recomputeDistance {
            return
        }
        lastComputedOrigin = origin
        lastComputedProfile = profile
        let catalog = catalog
        let gazetteer = gazetteer
        let profile = profile
        computeTask?.cancel()
        computeTask = Task { [weak self] in
            let result = await Self.compute(catalog: catalog, gazetteer: gazetteer, origin: origin, profile: profile)
            guard !Task.isCancelled, let self else { return }
            self.snapshot = result
            self.nearestTownName = result.town?.name
            self.nearestTownDistance = result.townDistance
            self.hasAnswers = true
            // Maps ETAs for what the dashboard shows first; estimates stand meanwhile.
            let top = Essential.allCases.flatMap { result.answers[$0]?.prefix(3) ?? [] }
            await self.eta.refresh(Array(top), from: origin)
        }
    }

    @concurrent
    private nonisolated static func compute(
        catalog: PlaceCatalog, gazetteer: TownGazetteer, origin: Coordinate, profile: TravelProfile
    ) async -> AnswerSnapshot {
        var answers: [Essential: [PlaceHit]] = [:]
        for essential in Essential.allCases {
            answers[essential] = catalog.answers(for: essential, near: origin, profile: profile, limit: 25)
        }
        var topUps: [TopUp: [PlaceHit]] = [:]
        for topUp in TopUp.allCases {
            topUps[topUp] = catalog.nearest([topUp.kind], to: origin, limit: 25)
        }
        let town = gazetteer.nearest(to: origin)
        return AnswerSnapshot(origin: origin, answers: answers, topUps: topUps, town: town?.town, townDistance: town?.distanceMeters)
    }

    // MARK: Loading

    /// Decodes the three bundled files in parallel and indexes the places as one catalog:
    /// `places.json` (the essentials and top-ups) then `discover.json` (things worth seeing,
    /// for Discover). Discover is additive: if its file is missing or unreadable the app
    /// still has everything it had before, and only Discover goes quiet.
    @concurrent
    private nonisolated static func loadBundledData() async -> (PlaceCatalog?, TownGazetteer?) {
        async let essentials = decodePlaces("places")
        async let discoveries = decodePlaces("discover")
        async let gazetteer = decodeTowns()
        guard let essentials = await essentials else { return (nil, await gazetteer) }
        let files = [essentials] + [await discoveries].compactMap { $0 }
        return (PlaceCatalog(files: files), await gazetteer)
    }

    @concurrent
    private nonisolated static func decodePlaces(_ name: String) async -> PlacesFile? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { return nil }
        return try? JSONDecoder().decode(PlacesFile.self, from: data)
    }

    @concurrent
    private nonisolated static func decodeTowns() async -> TownGazetteer? {
        Bundle.main.url(forResource: "towns", withExtension: "json").flatMap { try? TownGazetteer.load(from: $0) }
    }
}

#if DEBUG
/// `-sallyMeasureLaunch`: prints process-start-to-data-ready time, the data load on its own
/// (decode and index, from `start()`), and the memory footprint
/// once the dataset is loaded, for comparing dataset changes. DEBUG only.
nonisolated enum LaunchMetrics {
    static func report(places: Int, loadSeconds: TimeInterval) {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, 4, &info, &size, nil, 0)
        let started = info.kp_proc.p_starttime
        let startSeconds = Double(started.tv_sec) + Double(started.tv_usec) / 1_000_000
        let elapsed = Date().timeIntervalSince1970 - startSeconds
        var vm = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let footprint = result == KERN_SUCCESS ? Double(vm.phys_footprint) / 1_048_576 : -1
        print(String(format: "SALLY_METRICS launch-to-ready %.0f ms, data load %.0f ms, footprint %.1f MB, %d places", elapsed * 1000, loadSeconds * 1000, footprint, places))
    }
}
#endif

/// Answers worked out for one origin. Immutable.
nonisolated struct AnswerSnapshot: Sendable {
    let origin: Coordinate?
    let answers: [Essential: [PlaceHit]]
    let topUps: [TopUp: [PlaceHit]]
    let town: Town?
    let townDistance: Double?

    static let empty = AnswerSnapshot(origin: nil, answers: [:], topUps: [:], town: nil, townDistance: nil)
}

/// One request to show a root tab, and for Search optionally a screen in its stack. Each
/// request is distinct, so asking for the same tab twice still switches.
struct TabRequest: Equatable {
    let tab: AppTab
    var route: SearchRoute?
    let id = UUID()
}

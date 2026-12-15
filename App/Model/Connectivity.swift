import Network
import Observation

/// Whether there is a network path, for quiet offline notes. Sally never blocks on the
/// network; this only decides whether to say that drive times are estimates.
@Observable
final class Connectivity {
    static let shared = Connectivity()

    private(set) var isOnline = true

    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "nz.malin.sally.connectivity"))
    }
}

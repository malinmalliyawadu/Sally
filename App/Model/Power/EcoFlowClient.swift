import Foundation
import SallyCore

/// Asks EcoFlow's cloud how the River 2 Pro is doing, through the official IoT Open API. The
/// River has to be on Wi-Fi with internet (the phone's hotspot does), and so does the phone.
/// Finds which regional host knows the account, and the River's serial, once, then remembers
/// both.
@Observable
final class EcoFlowClient {
    enum Status: Equatable {
        /// No keys entered.
        case notSetUp
        /// Asking.
        case connecting
        /// Heard from the cloud; `riverOnline` says whether the River itself is reporting.
        case connected(riverOnline: Bool)
        /// EcoFlow refused the keys, with its message.
        case refused(String)
        /// The account has no River on it.
        case noRiver
        /// No signal, or EcoFlow did not answer. The last reading stands.
        case offline
    }

    private(set) var status: Status = .notSetUp

    private var accessKey: String?
    private var secretKey: String?

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let host = "power.ecoflow.host"
        static let serial = "power.ecoflow.serial"
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    var isSetUp: Bool { accessKey != nil && secretKey != nil }

    func setKeys(access: String?, secret: String?) {
        let changed = access != accessKey || secret != secretKey
        accessKey = access
        secretKey = secret
        if changed {
            defaults.removeObject(forKey: Keys.host)
            defaults.removeObject(forKey: Keys.serial)
        }
        status = isSetUp ? (changed ? .connecting : status) : .notSetUp
    }

    /// The River's figures now, or nil (with `status` saying why). Only while the River itself
    /// is reporting: when it is off Wi-Fi the cloud still answers with its last figures, and
    /// those must not pass for live ones.
    func fetch() async -> RiverReading? {
        guard let accessKey, let secretKey else {
            status = .notSetUp
            return nil
        }
        if status == .notSetUp { status = .connecting }
        guard let (host, river) = await locate(accessKey: accessKey, secretKey: secretKey) else { return nil }
        guard river.isOnline else {
            status = .connected(riverOnline: false)
            return nil
        }
        guard let data = await get(host: host, path: EcoFlowOpenAPI.quotaPath, params: ["sn": river.serial],
                                   accessKey: accessKey, secretKey: secretKey)
        else {
            status = .offline
            return nil
        }
        switch EcoFlowOpenAPI.river(from: data, at: AppClock.now) {
        case .success(let reading):
            status = .connected(riverOnline: true)
            return reading
        case .failure(.refused(let code, let message)):
            status = .refused(Self.words(code: code, message: message))
            return nil
        case .failure:
            status = .connected(riverOnline: false)
            return nil
        }
    }

    /// The host that knows these keys, and the River as the device list has it now. The host
    /// is remembered once found; until then each is asked in turn.
    private func locate(accessKey: String, secretKey: String) async -> (String, EcoFlowOpenAPI.Device)? {
        let remembered = defaults.string(forKey: Keys.host)
        var refusal: String?
        var reachedAny = false
        for host in remembered.map({ [$0] }) ?? EcoFlowOpenAPI.hosts {
            guard let data = await get(host: host, path: EcoFlowOpenAPI.deviceListPath, params: [:],
                                       accessKey: accessKey, secretKey: secretKey)
            else { continue }
            reachedAny = true
            switch EcoFlowOpenAPI.devices(from: data) {
            case .success(let devices):
                let serial = defaults.string(forKey: Keys.serial)
                guard let river = devices.first(where: { $0.serial == serial }) ?? EcoFlowOpenAPI.river(in: devices) else {
                    status = .noRiver
                    return nil
                }
                defaults.set(host, forKey: Keys.host)
                defaults.set(river.serial, forKey: Keys.serial)
                return (host, river)
            case .failure(.refused(let code, let message)):
                refusal = Self.words(code: code, message: message)
            case .failure:
                continue
            }
        }
        if !reachedAny {
            status = .offline
        } else {
            // A remembered host that now refuses may mean the keys moved region: start over.
            if remembered != nil { defaults.removeObject(forKey: Keys.host) }
            status = .refused(refusal ?? "EcoFlow did not recognise the keys")
        }
        return nil
    }

    private func get(host: String, path: String, params: [String: String], accessKey: String, secretKey: String) async -> Data? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        if !params.isEmpty {
            components.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        let headers = EcoFlowOpenAPI.headers(
            params: params, accessKey: accessKey, secretKey: secretKey,
            nonce: String(Int.random(in: 100_000...999_999)),
            timestamp: String(Int64(Date().timeIntervalSince1970 * 1000))
        )
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    #if DEBUG
    /// For `-sallyPower`: says it is set up and hearing the River, without any keys.
    func debugPretend(setUp: Bool) {
        accessKey = setUp ? "debug" : nil
        secretKey = setUp ? "debug" : nil
        status = setUp ? .connected(riverOnline: true) : .notSetUp
    }
    #endif

    private static func words(code: String, message: String?) -> String {
        if let message, !message.isEmpty { return "EcoFlow said: \(message)" }
        return "EcoFlow refused the keys (code \(code))"
    }
}

import Foundation
#if canImport(CommonCrypto)
import CommonCrypto
#endif

// MARK: - EcoFlow IoT Open API

/// EcoFlow's official developer API, which is how Sally hears from the River 2 Pro: the River
/// reports to EcoFlow's cloud over Wi-Fi and Sally asks the cloud. Keys come from
/// developer.ecoflow.com (Security, Create keys) for the same account the River is on.
///
/// Every request is signed: the query parameters sorted by key, then `accessKey`, `nonce` and
/// `timestamp`, joined as `k=v&...` and signed with HMAC-SHA256 under the secret key. The
/// signature and those three values travel as headers. Pure here; the app does the networking.
public enum EcoFlowOpenAPI {
    /// Hosts to try, nearest first. EcoFlow names no New Zealand host; Australian accounts
    /// answer on api-a, the rest on the global host.
    public static let hosts = ["api-a.ecoflow.com", "api.ecoflow.com", "api-e.ecoflow.com"]

    public static let deviceListPath = "/iot-open/sign/device/list"
    public static let quotaPath = "/iot-open/sign/device/quota/all"

    /// The text that is signed, for `params` and the three header values.
    public static func signingString(params: [String: String], accessKey: String, nonce: String, timestamp: String) -> String {
        let sorted = params.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        let auth = ["accessKey=\(accessKey)", "nonce=\(nonce)", "timestamp=\(timestamp)"]
        return (sorted + auth).joined(separator: "&")
    }

    /// The four headers for a request with `params`, signed with `secretKey`.
    public static func headers(params: [String: String], accessKey: String, secretKey: String,
                               nonce: String, timestamp: String) -> [String: String] {
        let text = signingString(params: params, accessKey: accessKey, nonce: nonce, timestamp: timestamp)
        return [
            "accessKey": accessKey,
            "nonce": nonce,
            "timestamp": timestamp,
            "sign": hmacSHA256Hex(text, key: secretKey),
        ]
    }

    static func hmacSHA256Hex(_ text: String, key: String) -> String {
        #if canImport(CommonCrypto)
        var mac = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        let keyBytes = Array(key.utf8)
        let textBytes = Array(text.utf8)
        CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256), keyBytes, keyBytes.count, textBytes, textBytes.count, &mac)
        return mac.map { String(format: "%02x", $0) }.joined()
        #else
        return ""
        #endif
    }

    /// What the API said, when it said something other than success.
    public enum Failure: Error, Equatable, Sendable {
        /// The keys were refused, or this host does not know the account.
        case refused(code: String, message: String?)
        /// The answer could not be read.
        case unreadable
        /// The account has no River.
        case noDevice
    }

    public struct Device: Equatable, Sendable {
        public let serial: String
        public let name: String?
        public let product: String?
        public let isOnline: Bool
    }

    /// The account's devices from `device/list`.
    public static func devices(from json: Data) -> Result<[Device], Failure> {
        envelope(json).flatMap { data in
            guard let list = data as? [[String: Any]] else { return .failure(.unreadable) }
            return .success(list.compactMap { entry in
                guard let serial = entry["sn"] as? String else { return nil }
                return Device(
                    serial: serial,
                    name: entry["deviceName"] as? String,
                    product: entry["productName"] as? String,
                    isOnline: number(entry["online"]).map { $0 == 1 } ?? false
                )
            })
        }
    }

    /// The River among `devices`: a River 2 Pro by product name or serial (R62...), else any
    /// River, else the only device.
    public static func river(in devices: [Device]) -> Device? {
        func isRiver2Pro(_ d: Device) -> Bool {
            (d.product ?? "").range(of: "river 2 pro", options: .caseInsensitive) != nil || d.serial.hasPrefix("R62")
        }
        return devices.first(where: isRiver2Pro)
            ?? devices.first { ($0.product ?? $0.name ?? "").range(of: "river", options: .caseInsensitive) != nil }
            ?? (devices.count == 1 ? devices.first : nil)
    }

    /// A River's figures from `device/quota/all`.
    public static func river(from json: Data, at date: Date) -> Result<RiverReading, Failure> {
        envelope(json).flatMap { data in
            guard let quota = data as? [String: Any] else { return .failure(.unreadable) }
            return RiverReading(quota: quota, at: date).map(Result.success) ?? .failure(.unreadable)
        }
    }

    private static func envelope(_ json: Data) -> Result<Any, Failure> {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else {
            return .failure(.unreadable)
        }
        let code = (object["code"] as? String) ?? number(object["code"]).map { String(Int($0)) } ?? "?"
        guard code == "0" else { return .failure(.refused(code: code, message: object["message"] as? String)) }
        guard let data = object["data"] else { return .failure(.unreadable) }
        return .success(data)
    }

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: n.doubleValue
        case let s as String: Double(s)
        default: nil
        }
    }
}

/// What the River 2 Pro said, and when.
public struct RiverReading: Codable, Equatable, Sendable {
    public let date: Date
    /// 0 to 100, as the River's own screen shows it.
    public let percent: Int
    public let wattsIn: Int
    public let wattsOut: Int
    /// The XT60 input, only when the River knows it is a solar panel.
    public let solarWatts: Int?
    /// From the wall, at the gym or on a powered site.
    public let acInWatts: Int?
    /// Minutes to full while charging, to empty while not; nil when the River does not say.
    public let minutesToFull: Int?
    public let minutesToEmpty: Int?

    public init(date: Date, percent: Int, wattsIn: Int, wattsOut: Int, solarWatts: Int? = nil,
                acInWatts: Int? = nil, minutesToFull: Int? = nil, minutesToEmpty: Int? = nil) {
        self.date = date
        self.percent = percent
        self.wattsIn = wattsIn
        self.wattsOut = wattsOut
        self.solarWatts = solarWatts
        self.acInWatts = acInWatts
        self.minutesToFull = minutesToFull
        self.minutesToEmpty = minutesToEmpty
    }

    /// From the flat `quota/all` keys (hassio-ecoflow-cloud's River 2 Pro table).
    init?(quota: [String: Any], at date: Date) {
        func value(_ key: String) -> Double? { EcoFlowOpenAPI.number(quota[key]) }
        guard let soc = value("bms_emsStatus.lcdShowSoc") ?? value("pd.soc") ?? value("bms_bmsStatus.soc"),
              (0...100).contains(soc)
        else { return nil }
        self.date = date
        percent = Int(soc.rounded())
        wattsIn = Int(value("pd.wattsInSum") ?? 0)
        wattsOut = Int(value("pd.wattsOutSum") ?? 0)
        // The XT60 port is solar only when the River says so (2); 1 is a car or adapter.
        if value("mppt.chgType") == 2, var watts = value("mppt.inWatts") {
            // Some EcoFlow models report tenths of a watt; a River 2 Pro takes at most 220 W.
            if watts > 400 { watts /= 10 }
            solarWatts = Int(watts.rounded())
        } else {
            solarWatts = nil
        }
        acInWatts = value("inv.inputWatts").map { Int($0) }
        let remain = value("pd.remainTime").map { Int($0) }
        let charging = (value("bms_emsStatus.chgState") == 1) || (wattsIn > wattsOut && wattsIn > 0)
        if let remain, remain != 0, abs(remain) < 6000 {
            minutesToFull = remain > 0 ? remain : nil
            minutesToEmpty = remain < 0 ? -remain : nil
        } else if charging, let full = value("bms_emsStatus.chgRemainTime"), full > 0, full < 6000 {
            minutesToFull = Int(full)
            minutesToEmpty = nil
        } else if !charging, let empty = value("bms_emsStatus.dsgRemainTime"), empty > 0, empty < 6000 {
            minutesToFull = nil
            minutesToEmpty = Int(empty)
        } else {
            minutesToFull = nil
            minutesToEmpty = nil
        }
    }

    public var isCharging: Bool { wattsIn > wattsOut && wattsIn >= 5 }
}

import Foundation
#if canImport(CommonCrypto)
import CommonCrypto
#endif

// MARK: - Victron Instant Readout

/// Victron's "Instant Readout": SmartSolar chargers and SmartShunts broadcast their live
/// figures in Bluetooth LE manufacturer data, encrypted with a key per device that VictronConnect
/// shows under Product info. Nothing connects or pairs, so VictronConnect keeps working and the
/// van's controller never notices Sally.
///
/// Layout of the manufacturer data as iOS hands it over, company id included:
///
/// | Bytes | What |
/// |---|---|
/// | 0-1 | company id 0x02E1, little-endian |
/// | 2 | 0x10, a product advertisement |
/// | 3 | unused |
/// | 4-5 | product id, little-endian |
/// | 6 | record type: 0x01 solar charger, 0x02 battery monitor |
/// | 7-8 | nonce, little-endian |
/// | 9 | the key's first byte, a check |
/// | 10... | AES-128-CTR ciphertext |
///
/// Source: Victron's "Extra manufacturer data" (2022-12-14) and keshavdv/victron-ble.
public enum VictronReadout {
    public static let companyID: UInt16 = 0x02E1

    public enum RecordType: UInt8, Sendable {
        case solarCharger = 0x01
        case batteryMonitor = 0x02
    }

    /// The broadcast before decryption.
    public struct Envelope: Equatable, Sendable {
        public let productID: UInt16
        public let recordType: UInt8
        public let nonce: UInt16
        public let keyCheck: UInt8
        public let ciphertext: Data
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Not a Victron product advertisement.
        case notVictron
        /// A Victron broadcast of a kind Sally does not read.
        case unsupportedRecord(UInt8)
        /// The key is not this device's, or has changed since (it changes with the PIN).
        case wrongKey
        /// The key is not 32 hexadecimal characters.
        case badKey
        /// Decoded, but the figures are not believable: almost certainly a wrong key that
        /// passed the one-byte check.
        case implausible
    }

    /// Reads the envelope from manufacturer data as iOS reports it (company id first).
    public static func envelope(_ data: Data) -> Envelope? {
        let bytes = [UInt8](data)
        guard bytes.count >= 11,
              UInt16(bytes[0]) | UInt16(bytes[1]) << 8 == companyID,
              bytes[2] == 0x10
        else { return nil }
        return Envelope(
            productID: UInt16(bytes[4]) | UInt16(bytes[5]) << 8,
            recordType: bytes[6],
            nonce: UInt16(bytes[7]) | UInt16(bytes[8]) << 8,
            keyCheck: bytes[9],
            ciphertext: Data(bytes[10...])
        )
    }

    /// The 16-byte key from its 32 hexadecimal characters, spaces and case ignored.
    public static func key(hex: String) -> Data? {
        let clean = hex.lowercased().filter { !$0.isWhitespace }
        guard clean.count == 32 else { return nil }
        var out = Data(capacity: 16)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            guard let byte = UInt8(clean[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }

    /// What one broadcast says, decrypted with `key`.
    public enum Reading: Equatable, Sendable {
        case solar(SolarChargerRecord)
        case battery(BatteryMonitorRecord)
    }

    public static func decode(_ data: Data, key: Data) -> Result<Reading, Failure> {
        guard let envelope = envelope(data) else { return .failure(.notVictron) }
        guard let type = RecordType(rawValue: envelope.recordType) else {
            return .failure(.unsupportedRecord(envelope.recordType))
        }
        guard key.count == 16 else { return .failure(.badKey) }
        guard envelope.keyCheck == key[key.startIndex] else { return .failure(.wrongKey) }
        guard let plain = decrypt(envelope.ciphertext, key: key, nonce: envelope.nonce) else {
            return .failure(.badKey)
        }
        switch type {
        case .solarCharger:
            guard let record = SolarChargerRecord(plain), record.isPlausible else { return .failure(.implausible) }
            return .success(.solar(record))
        case .batteryMonitor:
            guard let record = BatteryMonitorRecord(plain), record.isPlausible else { return .failure(.implausible) }
            return .success(.battery(record))
        }
    }

    /// AES-128-CTR with the counter block `[nonce lo, nonce hi, 0 × 14]`. Records are at most 16
    /// bytes, so one block of key stream always covers them.
    static func decrypt(_ ciphertext: Data, key: Data, nonce: UInt16) -> Data? {
        var counter = [UInt8](repeating: 0, count: 16)
        counter[0] = UInt8(nonce & 0xFF)
        counter[1] = UInt8(nonce >> 8)
        guard let stream = aesBlock(counter, key: [UInt8](key)) else { return nil }
        let cipher = [UInt8](ciphertext.prefix(16))
        return Data(zip(cipher, stream).map { $0 ^ $1 })
    }

    private static func aesBlock(_ block: [UInt8], key: [UInt8]) -> [UInt8]? {
        #if canImport(CommonCrypto)
        var out = [UInt8](repeating: 0, count: 16 + kCCBlockSizeAES128)
        var moved = 0
        let outCount = out.count
        let status = out.withUnsafeMutableBytes { outBytes in
            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                    key, key.count, nil, block, block.count, outBytes.baseAddress, outCount, &moved)
        }
        guard status == kCCSuccess, moved >= 16 else { return nil }
        return Array(out.prefix(16))
        #else
        return nil
        #endif
    }
}

/// Reads little-endian bit fields, lowest bit first, as Victron packs its records.
struct BitReader {
    private let bytes: [UInt8]
    private(set) var offset = 0

    init(_ data: Data) { bytes = [UInt8](data) }

    var bitsLeft: Int { bytes.count * 8 - offset }

    /// The next `count` bits as an unsigned number, or nil past the end.
    mutating func unsigned(_ count: Int) -> UInt32? {
        guard count <= bitsLeft else { return nil }
        var value: UInt32 = 0
        for bit in 0..<count {
            let at = offset + bit
            if bytes[at / 8] >> (at % 8) & 1 == 1 { value |= 1 << bit }
        }
        offset += count
        return value
    }

    /// The next `count` bits as a two's complement number.
    mutating func signed(_ count: Int) -> Int32? {
        guard let raw = unsigned(count) else { return nil }
        let sign: UInt32 = 1 << (count - 1)
        return raw & sign == 0 ? Int32(raw) : Int32(raw) - Int32(1 << count)
    }
}

/// A SmartSolar or BlueSolar MPPT's broadcast. Nil fields were not available.
public struct SolarChargerRecord: Codable, Equatable, Sendable {
    public let state: ChargerState
    /// 0 when all is well; Victron's MPPT error code otherwise.
    public let error: UInt8?
    public let batteryVolts: Double?
    /// Out of the charger into the battery (negative when the load output draws more).
    public let batteryAmps: Double?
    public let yieldTodayKWh: Double?
    public let pvWatts: Int?
    public let loadAmps: Double?

    init?(_ plain: Data) {
        var bits = BitReader(plain)
        guard let rawState = bits.unsigned(8) else { return nil }
        state = ChargerState(rawValue: UInt8(rawState)) ?? .unknown
        error = bits.unsigned(8).flatMap { $0 == 0xFF ? nil : UInt8($0) }
        batteryVolts = bits.signed(16).flatMap { $0 == 0x7FFF ? nil : Double($0) / 100 }
        batteryAmps = bits.signed(16).flatMap { $0 == 0x7FFF ? nil : Double($0) / 10 }
        yieldTodayKWh = bits.unsigned(16).flatMap { $0 == 0xFFFF ? nil : Double($0) / 100 }
        pvWatts = bits.unsigned(16).flatMap { $0 == 0xFFFF ? nil : Int($0) }
        loadAmps = bits.unsigned(9).flatMap { $0 == 0x1FF ? nil : Double($0) / 10 }
    }

    public init(state: ChargerState, error: UInt8? = 0, batteryVolts: Double?, batteryAmps: Double?,
                yieldTodayKWh: Double?, pvWatts: Int?, loadAmps: Double? = nil) {
        self.state = state
        self.error = error
        self.batteryVolts = batteryVolts
        self.batteryAmps = batteryAmps
        self.yieldTodayKWh = yieldTodayKWh
        self.pvWatts = pvWatts
        self.loadAmps = loadAmps
    }

    /// A wrong key that slips past the one-byte check decodes to noise; noise rarely lands on a
    /// known state with a 12 to 48 V battery and believable solar.
    var isPlausible: Bool {
        guard state != .unknown else { return false }
        if let volts = batteryVolts, !(6...70).contains(volts) { return false }
        if let watts = pvWatts, watts > 10_000 { return false }
        if let kwh = yieldTodayKWh, kwh > 100 { return false }
        return true
    }
}

/// What an MPPT is doing, from Victron's device state.
public enum ChargerState: UInt8, Sendable, Codable {
    case off = 0
    case lowPower = 1
    case fault = 2
    case bulk = 3
    case absorption = 4
    case float = 5
    case storage = 6
    case equalize = 7
    case startingUp = 245
    case repeatedAbsorption = 246
    case recondition = 247
    case batterySafe = 248
    case externalControl = 252
    case unknown = 255

    /// Charging hard: the battery takes all the sun can give, so solar watts measure the sun.
    public var isBulk: Bool { self == .bulk }

    /// The charger is topping off or holding a battery that is full or nearly so.
    public var isFinishing: Bool {
        switch self {
        case .absorption, .repeatedAbsorption, .float, .storage, .equalize: true
        default: false
        }
    }
}

/// A SmartShunt or BMV battery monitor's broadcast. Nil fields were not available.
public struct BatteryMonitorRecord: Codable, Equatable, Sendable {
    public let minutesToGo: Int?
    public let batteryVolts: Double?
    public let batteryAmps: Double?
    public let consumedAh: Double?
    /// 0 to 100.
    public let stateOfCharge: Double?

    init?(_ plain: Data) {
        var bits = BitReader(plain)
        guard let ttg = bits.unsigned(16) else { return nil }
        minutesToGo = ttg == 0xFFFF ? nil : Int(ttg)
        batteryVolts = bits.signed(16).flatMap { $0 == 0x7FFF ? nil : Double($0) / 100 }
        _ = bits.unsigned(16)  // alarm reason
        _ = bits.unsigned(16)  // aux, mid point or temperature
        _ = bits.unsigned(2)   // which of those
        // Not available is all 22 bits set, which as a signed number would read -1 mA.
        batteryAmps = bits.unsigned(22).flatMap { raw in
            raw == 0x3FFFFF ? nil : Double(raw & 0x200000 == 0 ? Int32(raw) : Int32(raw) - (1 << 22)) / 1000
        }
        consumedAh = bits.unsigned(20).flatMap { $0 == 0xFFFFF ? nil : -Double($0) / 10 }
        stateOfCharge = bits.unsigned(10).flatMap { $0 == 0x3FF ? nil : Double($0) / 10 }
    }

    public init(minutesToGo: Int?, batteryVolts: Double?, batteryAmps: Double?, consumedAh: Double?, stateOfCharge: Double?) {
        self.minutesToGo = minutesToGo
        self.batteryVolts = batteryVolts
        self.batteryAmps = batteryAmps
        self.consumedAh = consumedAh
        self.stateOfCharge = stateOfCharge
    }

    var isPlausible: Bool {
        if let volts = batteryVolts, !(6...70).contains(volts) { return false }
        if let soc = stateOfCharge, !(0...100).contains(soc) { return false }
        return true
    }
}

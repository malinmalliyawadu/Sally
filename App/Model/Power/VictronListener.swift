import CoreBluetooth
import Foundation
import SallyCore

/// Listens for the Victron controller's Instant Readout broadcasts. Nothing connects or pairs:
/// Sally hears what the controller announces to anyone nearby and decrypts it with its key.
///
/// It listens in short bursts while Sally is open (iOS does not deliver these broadcasts in
/// the background): until it hears a good reading or `burst` passes, then rests for `rest`,
/// or less while the Power screen is open. The Bluetooth permission is only asked for once a
/// key has been entered.
@Observable
final class VictronListener: NSObject {
    enum Status: Equatable {
        /// No key entered.
        case notSetUp
        /// Bluetooth is off in Control Centre or Settings.
        case bluetoothOff
        /// Sally may not use Bluetooth: Settings, Sally, Bluetooth.
        case bluetoothDenied
        /// Listening, nothing heard yet.
        case listening
        /// Heard the controller.
        case heard
        /// A Victron controller is broadcasting, but not with this key.
        case wrongKey
    }

    private(set) var status: Status = .notSetUp

    /// Called on the main actor with each good reading.
    var onReading: ((VictronReadout.Reading, Date) -> Void)?

    private var central: CBCentralManager?
    private var key: Data?
    private var wanted = false
    private var eager = false
    private var bursting: Task<Void, Never>?
    private var heardThisBurst = false
    private var lastDecode: Date = .distantPast
    /// The peripheral that last decoded with the key, preferred once known.
    private var knownPeripheral: UUID?

    static let burst: Duration = .seconds(12)
    static let rest: Duration = .seconds(45)
    static let eagerRest: Duration = .seconds(4)

    /// Sets the key (32 hex characters), or clears it.
    func setKey(_ hex: String?) {
        key = hex.flatMap(VictronReadout.key(hex:))
        knownPeripheral = nil
        if key == nil {
            stop()
            status = .notSetUp
        } else if wanted {
            start(eager: eager)
        }
    }

    /// Listens while Sally is open. `eager` listens almost continuously, for the Power screen.
    func start(eager: Bool) {
        wanted = true
        self.eager = eager
        guard key != nil else {
            status = .notSetUp
            return
        }
        if central == nil {
            // Asks for the Bluetooth permission the first time.
            central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            return
        }
        guard central?.state == .poweredOn else { return }
        bursting?.cancel()
        bursting = Task { await burstLoop() }
    }

    func stop() {
        wanted = false
        bursting?.cancel()
        bursting = nil
        if central?.isScanning == true { central?.stopScan() }
    }

    private func burstLoop() async {
        while !Task.isCancelled, wanted, let central, central.state == .poweredOn {
            heardThisBurst = false
            if status != .heard && status != .wrongKey { status = .listening }
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            let started = ContinuousClock.now
            while !Task.isCancelled, !heardThisBurst, ContinuousClock.now - started < Self.burst {
                try? await Task.sleep(for: .milliseconds(250))
            }
            if central.isScanning { central.stopScan() }
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: eager ? Self.eagerRest : Self.rest)
        }
    }

    fileprivate func heard(_ data: Data, from peripheral: UUID) {
        guard let key, VictronReadout.envelope(data) != nil else { return }
        if let knownPeripheral, knownPeripheral != peripheral { return }
        // The controller repeats itself about once a second; one reading in two seconds is plenty.
        let now = Date()
        guard now.timeIntervalSince(lastDecode) > 2 else { return }
        switch VictronReadout.decode(data, key: key) {
        case .success(let reading):
            lastDecode = now
            knownPeripheral = peripheral
            status = .heard
            heardThisBurst = true
            onReading?(reading, AppClock.now)
        case .failure(.wrongKey), .failure(.implausible):
            // Another Victron device nearby (a neighbour's van) fails too, so only say the key
            // is wrong when nothing has ever decoded.
            if status != .heard { status = .wrongKey }
        case .failure:
            break
        }
    }
}

extension VictronListener: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if wanted { start(eager: eager) }
        case .poweredOff:
            status = key == nil ? .notSetUp : .bluetoothOff
        case .unauthorized:
            status = .bluetoothDenied
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data else { return }
        heard(data, from: peripheral.identifier)
    }
}

import Foundation
import Testing
@testable import SallyCore

private func hex(_ text: String) -> Data {
    var data = Data()
    var index = text.startIndex
    while index < text.endIndex {
        let next = text.index(index, offsetBy: 2)
        data.append(UInt8(text[index..<next], radix: 16)!)
        index = next
    }
    return data
}

/// victron-ble's solar charger test vector, with the company id iOS puts in front.
private let victronAdvert = hex("e102" + "100242a0016207adceb37b605d7e0ee21b24df5c")
private let victronKey = VictronReadout.key(hex: "adeccb947395801a4dd45a2eaa44bf17")!

@Suite("Victron Instant Readout")
struct VictronReadoutTests {
    @Test func `the envelope names a solar charger with its nonce and key check`() throws {
        let envelope = try #require(VictronReadout.envelope(victronAdvert))
        #expect(envelope.productID == 0xA042)
        #expect(envelope.recordType == 0x01)
        #expect(envelope.nonce == 0x0762)
        #expect(envelope.keyCheck == 0xAD)
        #expect(envelope.ciphertext.count == 12)
    }

    @Test func `the test vector decrypts to victron-ble's figures`() throws {
        guard case .success(.solar(let record)) = VictronReadout.decode(victronAdvert, key: victronKey) else {
            Issue.record("did not decode")
            return
        }
        #expect(record.state == .absorption)
        #expect(record.error == 0)
        #expect(record.batteryVolts == 13.88)
        #expect(record.batteryAmps == 1.4)
        #expect(record.yieldTodayKWh == 0.03)
        #expect(record.pvWatts == 19)
    }

    @Test func `another device's key is caught by the check byte`() {
        let other = VictronReadout.key(hex: "00eccb947395801a4dd45a2eaa44bf17")!
        #expect(VictronReadout.decode(victronAdvert, key: other) == .failure(.wrongKey))
    }

    @Test func `a key that passes the check but is wrong reads as implausible, not as figures`() {
        let other = VictronReadout.key(hex: "ad000000000000000000000000000000")!
        #expect(VictronReadout.decode(victronAdvert, key: other) == .failure(.implausible))
    }

    @Test func `keys are 32 hex characters, spaces and case ignored`() {
        #expect(VictronReadout.key(hex: "ADECCB94 7395801A 4DD45A2E AA44BF17") == victronKey)
        #expect(VictronReadout.key(hex: "adeccb94") == nil)
        #expect(VictronReadout.key(hex: "zzeccb947395801a4dd45a2eaa44bf17") == nil)
    }

    @Test func `other companies and other Victron frames are not read`() {
        #expect(VictronReadout.decode(hex("4c00" + "100242a0016207adceb37b605d7e0ee21b24"), key: victronKey) == .failure(.notVictron))
        #expect(VictronReadout.decode(hex("e102" + "100242a0036207adceb37b605d7e0ee21b24"), key: victronKey) == .failure(.unsupportedRecord(3)))
    }

    @Test func `bits are read lowest first, little-endian, signed where asked`() {
        var bits = BitReader(Data([0b1010_0101, 0xFF, 0x7F]))
        #expect(bits.unsigned(4) == 0b0101)
        #expect(bits.unsigned(4) == 0b1010)
        #expect(bits.signed(16) == 0x7FFF)
        var negative = BitReader(Data([0xFE, 0xFF]))
        #expect(negative.signed(16) == -2)
        #expect(negative.unsigned(1) == nil)
    }

    @Test func `a battery monitor record reads its state of charge and current`() throws {
        // ttg 600 min, 13.20 V, alarm 0, aux 0, aux type 3, -2.5 A, consumed 12.0 Ah, 87.5 %.
        var bits: [Bool] = []
        func put(_ value: Int, _ count: Int) {
            for bit in 0..<count { bits.append((value >> bit) & 1 == 1) }
        }
        put(600, 16); put(1320, 16); put(0, 16); put(0, 16); put(3, 2)
        put((1 << 22) - 2500, 22); put(120, 20); put(875, 10)
        var bytes = [UInt8](repeating: 0, count: (bits.count + 7) / 8)
        for (i, on) in bits.enumerated() where on { bytes[i / 8] |= 1 << (i % 8) }
        let record = try #require(BatteryMonitorRecord(Data(bytes)))
        #expect(record.minutesToGo == 600)
        #expect(record.batteryVolts == 13.2)
        #expect(record.batteryAmps == -2.5)
        #expect(record.consumedAh == -12)
        #expect(record.stateOfCharge == 87.5)
    }
}

@Suite("EcoFlow Open API")
struct EcoFlowOpenAPITests {
    @Test func `the signed text is the sorted parameters then the three auth values`() {
        let text = EcoFlowOpenAPI.signingString(params: ["sn": "R621ZEB4XF123", "a": "1"], accessKey: "AK", nonce: "345164", timestamp: "1700000000000")
        #expect(text == "a=1&sn=R621ZEB4XF123&accessKey=AK&nonce=345164&timestamp=1700000000000")
        #expect(EcoFlowOpenAPI.signingString(params: [:], accessKey: "AK", nonce: "1", timestamp: "2") == "accessKey=AK&nonce=1&timestamp=2")
    }

    @Test func `the signature is lowercase hex HMAC-SHA256`() {
        #expect(EcoFlowOpenAPI.hmacSHA256Hex("The quick brown fox jumps over the lazy dog", key: "key")
                == "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
        let headers = EcoFlowOpenAPI.headers(params: [:], accessKey: "AK", secretKey: "SK", nonce: "1", timestamp: "2")
        #expect(headers["sign"] == EcoFlowOpenAPI.hmacSHA256Hex("accessKey=AK&nonce=1&timestamp=2", key: "SK"))
        #expect(headers["accessKey"] == "AK")
    }

    @Test func `the River is found among the account's devices`() throws {
        let json = Data("""
        {"code":"0","message":"Success","data":[
          {"sn":"HW51ZEH4SF111","deviceName":"Fridge","online":1,"productName":"Smart Plug"},
          {"sn":"R621ZEB4XF123","deviceName":"River","online":0,"productName":"RIVER 2 Pro"}]}
        """.utf8)
        let devices = try EcoFlowOpenAPI.devices(from: json).get()
        #expect(devices.count == 2)
        let river = try #require(EcoFlowOpenAPI.river(in: devices))
        #expect(river.serial == "R621ZEB4XF123")
        #expect(river.isOnline == false)
    }

    @Test func `a refusal carries its code and message`() {
        let json = Data(#"{"code":"8521","message":"signature is wrong"}"#.utf8)
        #expect(EcoFlowOpenAPI.devices(from: json) == .failure(.refused(code: "8521", message: "signature is wrong")))
    }

    @Test func `the quota reads charge, watts, solar and time to empty`() throws {
        let json = Data("""
        {"code":"0","data":{"bms_emsStatus.lcdShowSoc":64,"pd.soc":63,"pd.wattsInSum":0,"pd.wattsOutSum":48,
         "mppt.chgType":0,"mppt.inWatts":0,"inv.inputWatts":0,"pd.remainTime":-1320,"bms_emsStatus.chgState":2}}
        """.utf8)
        let reading = try EcoFlowOpenAPI.river(from: json, at: Date(timeIntervalSince1970: 0)).get()
        #expect(reading.percent == 64)
        #expect(reading.wattsOut == 48)
        #expect(reading.solarWatts == nil)
        #expect(reading.minutesToEmpty == 1320)
        #expect(reading.minutesToFull == nil)
        #expect(!reading.isCharging)
    }

    @Test func `solar on the River counts only when the River says the input is solar`() throws {
        let solar = Data(#"{"code":"0","data":{"pd.soc":40,"pd.wattsInSum":96,"pd.wattsOutSum":0,"mppt.chgType":2,"mppt.inWatts":960,"pd.remainTime":150}}"#.utf8)
        let reading = try EcoFlowOpenAPI.river(from: solar, at: .now).get()
        #expect(reading.solarWatts == 96)
        #expect(reading.minutesToFull == 150)
        #expect(reading.isCharging)
        let car = Data(#"{"code":"0","data":{"pd.soc":40,"pd.wattsInSum":96,"mppt.chgType":1,"mppt.inWatts":96}}"#.utf8)
        #expect(try EcoFlowOpenAPI.river(from: car, at: .now).get().solarWatts == nil)
    }
}

@Suite("Solar forecast")
struct SolarForecastTests {
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func `the Open-Meteo answer reads as hours of light`() throws {
        let json = Data("""
        {"hourly":{"time":[1800000000,1800003600,1800007200],"shortwave_radiation":[500,null,700]}}
        """.utf8)
        let forecast = try #require(SolarForecast(openMeteo: json, fetched: noon, coordinate: Coordinate(lat: -38.7, lon: 176.1)))
        #expect(forecast.hours.count == 2)
        #expect(forecast.hours.first?.wattsPerSquareMetre == 500)
    }

    @Test func `light between two times counts the part of each hour inside them`() {
        let forecast = SolarForecast(hours: [
            .init(end: noon, wattsPerSquareMetre: 600),
            .init(end: noon + 3600, wattsPerSquareMetre: 800),
        ], fetched: noon, coordinate: Coordinate(lat: 0, lon: 0))
        #expect(forecast.sunlight(from: noon - 3600, to: noon + 3600) == 1400)
        #expect(forecast.sunlight(from: noon - 1800, to: noon + 1800) == 700)
        #expect(forecast.sunlight(from: noon, to: noon) == 0)
    }

    @Test func `panels turn light into watt hours by their size and share`() {
        let array = SolarArray(ratedWatts: 200, yieldShare: 0.75)
        #expect(array.expectedWattHours(sunlight: 6000) == 900)
        #expect(array.expectedWatts(1000) == 150)
    }

    @Test func `the share learns only in bulk and good light, a tenth at a time`() {
        let array = SolarArray(ratedWatts: 200, yieldShare: 0.75)
        // 170 W under 1000 W/m² from 200 W of panels is a share of 0.85.
        let learnt = array.learning(pvWatts: 170, wattsPerSquareMetre: 1000, state: .bulk)
        #expect(abs(learnt.yieldShare - 0.76) < 0.0001)
        #expect(array.learning(pvWatts: 170, wattsPerSquareMetre: 1000, state: .float) == array)
        #expect(array.learning(pvWatts: 40, wattsPerSquareMetre: 200, state: .bulk) == array)
        // A wild reading is held to the range before it teaches.
        #expect(array.learning(pvWatts: 5000, wattsPerSquareMetre: 1000, state: .bulk).yieldShare <= 1.0)
    }
}

@Suite("Power outlook")
struct PowerOutlookTests {
    /// 6 pm in Taupō, 2026-12-16.
    private let evening = ISO8601DateFormatter().date(from: "2026-12-16T05:00:00Z")!
    private let array = SolarArray(ratedWatts: 200)

    /// Flat sun from 6 am to 8 pm NZ time for today and tomorrow at `watts` W/m².
    private func forecast(today: Double, tomorrow: Double) -> SolarForecast {
        let calendar = Calendar.newZealand
        let midnight = calendar.startOfDay(for: evening)
        var hours: [SolarForecast.Hour] = []
        for day in 0..<2 {
            for hour in 1...24 {
                let end = midnight.addingTimeInterval(Double(day * 24 + hour) * 3600)
                let local = hour
                let sunny = (7...20).contains(local)
                hours.append(.init(end: end, wattsPerSquareMetre: sunny ? (day == 0 ? today : tomorrow) : 0))
            }
        }
        return SolarForecast(hours: hours, fetched: evening, coordinate: Coordinate(lat: -38.7, lon: 176.1))
    }

    private func charger(_ state: ChargerState, volts: Double, amps: Double = 0, pv: Int = 0) -> SolarChargerRecord {
        SolarChargerRecord(state: state, batteryVolts: volts, batteryAmps: amps, yieldTodayKWh: 0.62, pvWatts: pv)
    }

    private func river(_ percent: Int, in watts: Int = 0, at date: Date? = nil) -> RiverReading {
        RiverReading(date: date ?? evening, percent: percent, wattsIn: watts, wattsOut: 30)
    }

    @Test func `nothing heard is unknown`() {
        let outlook = PowerOutlook(charger: nil, chargerDate: nil, river: nil, forecast: nil, array: array, now: evening)
        #expect(outlook.verdict == .unknown)
    }

    @Test func `a float charger means a full house battery and no top-up`() {
        let outlook = PowerOutlook(charger: charger(.float, volts: 13.5), chargerDate: evening, river: river(80),
                                   forecast: nil, array: array, now: evening)
        #expect(outlook.house == .full)
        #expect(outlook.verdict == .fine)
        #expect(outlook.reason == "The house battery is full.")
    }

    @Test func `a low house battery before a dull day says plug in`() {
        let outlook = PowerOutlook(charger: charger(.off, volts: 12.98), chargerDate: evening, river: river(70),
                                   forecast: forecast(today: 0, tomorrow: 150), array: array, now: evening)
        #expect(outlook.house == .resting(.low))
        // 14 h × 150 W/m² × 0.2 × 0.75
        #expect(outlook.tomorrowWh == 315)
        #expect(outlook.verdict == .plugIn)
        #expect(outlook.reason == "The house battery is low, and tomorrow's sun should bring about 320 Wh.")
    }

    @Test func `a low house battery before a sunny day waits for the sun`() {
        let outlook = PowerOutlook(charger: charger(.off, volts: 12.98), chargerDate: evening, river: river(70),
                                   forecast: forecast(today: 0, tomorrow: 600), array: array, now: evening)
        #expect(outlook.verdict == .fine)
        #expect(outlook.reason == "Tomorrow's sun should bring about 1.3 kWh.")
    }

    @Test func `a very low house battery always says plug in`() {
        let outlook = PowerOutlook(charger: charger(.off, volts: 12.6), chargerDate: evening, river: nil,
                                   forecast: forecast(today: 0, tomorrow: 900), array: array, now: evening)
        #expect(outlook.verdict == .plugIn)
    }

    @Test func `a low River says charge it at the gym, unless it is charging`() {
        let low = PowerOutlook(charger: charger(.float, volts: 13.5), chargerDate: evening, river: river(22),
                               forecast: nil, array: array, now: evening)
        #expect(low.verdict == .chargeRiver)
        #expect(low.reason == "It's at 22%. Plug it in at the gym while you shower.")
        let charging = PowerOutlook(charger: nil, chargerDate: nil, river: river(22, in: 500),
                                    forecast: nil, array: array, now: evening)
        #expect(charging.verdict == .fine)
    }

    @Test func `readings older than six hours are not used`() {
        let old = evening.addingTimeInterval(-7 * 3600)
        let outlook = PowerOutlook(charger: charger(.off, volts: 12.6), chargerDate: old, river: river(10, at: old),
                                   forecast: nil, array: array, now: evening)
        #expect(outlook.verdict == .unknown)
        #expect(outlook.house == nil)
    }

    @Test func `bulk charging with current says charging, not a level`() {
        let outlook = PowerOutlook(charger: charger(.bulk, volts: 13.9, amps: 8, pv: 120), chargerDate: evening, river: nil,
                                   forecast: nil, array: array, now: evening)
        #expect(outlook.house == .charging)
        #expect(outlook.houseLevel == nil)
        #expect(outlook.solarWatts == 120)
        #expect(outlook.yieldTodayWh == 620)
    }

    @Test func `a battery monitor's percentage wins over the charger's voltage`() {
        let monitor = BatteryMonitorRecord(minutesToGo: nil, batteryVolts: 13.1, batteryAmps: -2, consumedAh: -30, stateOfCharge: 71)
        let outlook = PowerOutlook(charger: charger(.off, volts: 12.6), chargerDate: evening, monitor: monitor, monitorDate: evening,
                                   river: nil, forecast: nil, array: array, now: evening)
        #expect(outlook.house == .percent(71))
        #expect(outlook.verdict == .fine)
    }

    @Test func `the house bar is the shunt's percentage, else the middle of its band`() {
        func fraction(_ state: ChargerState, _ volts: Double, amps: Double = 0) -> Double? {
            PowerOutlook(charger: charger(state, volts: volts, amps: amps), chargerDate: evening, river: nil,
                         forecast: nil, array: array, now: evening).houseFraction
        }
        #expect(fraction(.float, 13.5) == 1)
        #expect(fraction(.absorption, 14.2) == 1)
        #expect(fraction(.off, 13.15) == 0.65)
        #expect(fraction(.off, 12.95) == 0.3)
        #expect(fraction(.off, 12.6) == 0.1)
        #expect(fraction(.bulk, 13.9, amps: 8) == nil)
        let monitor = BatteryMonitorRecord(minutesToGo: nil, batteryVolts: 13.1, batteryAmps: -2, consumedAh: -30, stateOfCharge: 71)
        let shunt = PowerOutlook(charger: nil, chargerDate: nil, monitor: monitor, monitorDate: evening,
                                 river: nil, forecast: nil, array: array, now: evening)
        #expect(shunt.houseFraction == 0.71)
    }

    @Test func `voltage bands for a 12 V lithium battery`() {
        #expect(PowerOutlook.HouseLevel.at(volts: 13.4) == .full)
        #expect(PowerOutlook.HouseLevel.at(volts: 13.15) == .good)
        #expect(PowerOutlook.HouseLevel.at(volts: 12.95) == .low)
        #expect(PowerOutlook.HouseLevel.at(volts: 12.7) == .veryLow)
    }

    @Test func `energy and power read plainly`() {
        #expect(PowerFormat.energy(315) == "320 Wh")
        #expect(PowerFormat.energy(1260) == "1.3 kWh")
        #expect(PowerFormat.power(142) == "142 W")
        #expect(PowerFormat.volts(13.2) == "13.20 V")
        #expect(PowerFormat.age(evening.addingTimeInterval(-300), now: evening) == "5 min ago")
    }
}

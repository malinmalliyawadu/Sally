import Foundation
import Security

/// The keys Sally needs to hear the van's power, kept in the Keychain on this phone only
/// (never synced, readable after the first unlock so a background refresh could use them).
///
/// - The Victron controller's Instant Readout key, 32 hex characters from VictronConnect.
/// - EcoFlow's developer access key and secret key, for the River 2 Pro.
nonisolated enum PowerKeys {
    enum Slot: String, CaseIterable {
        case victron = "victron.instantReadout"
        case ecoFlowAccess = "ecoflow.accessKey"
        case ecoFlowSecret = "ecoflow.secretKey"
    }

    private static let service = "nz.malin.sally.power"

    static func read(_ slot: Slot) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: slot.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8),
              !text.isEmpty
        else { return nil }
        return text
    }

    /// Stores `value`, or removes the slot when it is nil or blank.
    static func write(_ value: String?, to slot: Slot) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: slot.rawValue,
        ]
        SecItemDelete(match as CFDictionary)
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        var add = match
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}

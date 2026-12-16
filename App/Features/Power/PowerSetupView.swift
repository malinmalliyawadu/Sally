import SallyCore
import SwiftUI

/// Where Sally hears the van's power from: the Victron controller's Instant Readout key, the
/// EcoFlow developer keys for the River 2 Pro, and the size of the panels. Keys go into the
/// Keychain on this phone only. Reached from the Power screen and from Settings.
struct PowerSetupView: View {
    @Environment(VanPower.self) private var power
    @Environment(\.openURL) private var openURL

    @State private var victronKey = ""
    @State private var accessKey = ""
    @State private var secretKey = ""
    @State private var watts = ""
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case victron, access, secret, watts }

    var body: some View {
        Form {
            victronSection
            ecoFlowSection
            panelsSection
        }
        .foregroundStyle(Color.textPrimary)
        .scrollContentBackground(.hidden)
        .softScrollEdges()
        .background(Color.ground)
        .barTitle("Set up power")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .onAppear(perform: load)
        .onChange(of: focus) { old, _ in commit(old) }
        .onDisappear { commit(nil) }
    }

    // MARK: Victron

    private var victronSection: some View {
        Section {
            HStack(spacing: Space.sm) {
                TextField("Instant readout key", text: $victronKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .victron)
                    .submitLabel(.done)
                    .onSubmit { commit(.victron) }
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    victronKey = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    commit(.victron)
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .tint(Color.textPrimary)
            }
            if let status = victronStatus {
                Label(status.text, systemImage: status.symbol)
                    .font(.subheadline)
                    .foregroundStyle(status.isGood ? Color.textGood : Color.textSecondary)
            }
        } header: {
            Text("Victron solar controller")
        } footer: {
            Text("In VictronConnect, open the controller, tap the gear, then the menu and Product info. Turn on Instant readout via Bluetooth, tap Show by Instant readout details, and copy the encryption key. Sally only listens: VictronConnect keeps working, though the controller goes quiet while VictronConnect is connected to it.")
        }
        .listRowBackground(Color.panel)
    }

    private var victronStatus: (text: String, symbol: String, isGood: Bool)? {
        guard power.hasVictronKey else {
            return victronKey.isEmpty || VictronReadout.key(hex: victronKey) != nil
                ? nil : ("The key is 32 letters and numbers", "exclamationmark.triangle.fill", false)
        }
        switch power.victron.status {
        case .heard: return ("Hearing the controller", "checkmark.circle.fill", true)
        case .listening: return ("Listening. Stay near the van", "antenna.radiowaves.left.and.right", false)
        case .wrongKey: return ("A controller is nearby, but this isn't its key", "exclamationmark.triangle.fill", false)
        case .bluetoothOff: return ("Bluetooth is off", "exclamationmark.triangle.fill", false)
        case .bluetoothDenied: return ("Allow Bluetooth for Sally in Settings", "exclamationmark.triangle.fill", false)
        case .notSetUp: return nil
        }
    }

    // MARK: EcoFlow

    private var ecoFlowSection: some View {
        Section {
            TextField("Access key", text: $accessKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .access)
                .submitLabel(.next)
                .onSubmit { focus = .secret }
            SecureField("Secret key", text: $secretKey)
                .focused($focus, equals: .secret)
                .submitLabel(.done)
                .onSubmit { commit(.secret) }
            if let status = ecoFlowStatus {
                Label(status.text, systemImage: status.symbol)
                    .font(.subheadline)
                    .foregroundStyle(status.isGood ? Color.textGood : Color.textSecondary)
            }
            Button("Open the EcoFlow developer site") {
                if let url = URL(string: "https://developer.ecoflow.com") { openURL(url) }
            }
            .foregroundStyle(Color.textPrimary)
        } header: {
            Text("EcoFlow River 2 Pro")
        } footer: {
            Text("Sign up as a developer at developer.ecoflow.com with the account your River is on. Once EcoFlow approves it, which can take a few days, create keys under Security and paste them here. The River needs Wi-Fi with internet, and your phone's hotspot works.")
        }
        .listRowBackground(Color.panel)
    }

    private var ecoFlowStatus: (text: String, symbol: String, isGood: Bool)? {
        guard power.ecoFlow.isSetUp else { return nil }
        switch power.ecoFlow.status {
        case .connected(riverOnline: true): return ("Hearing the River", "checkmark.circle.fill", true)
        case .connected(riverOnline: false): return ("Keys work. The River isn't on Wi-Fi", "wifi.slash", false)
        case .connecting: return ("Asking EcoFlow", "antenna.radiowaves.left.and.right", false)
        case .refused(let words): return (words, "exclamationmark.triangle.fill", false)
        case .noRiver: return ("No River on this EcoFlow account", "exclamationmark.triangle.fill", false)
        case .offline: return ("No signal. Sally tries again when there is", "wifi.slash", false)
        case .notSetUp: return nil
        }
    }

    // MARK: Panels

    private var panelsSection: some View {
        Section {
            HStack {
                Text("Panels")
                Spacer()
                TextField("200", text: $watts)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focus, equals: .watts)
                    .frame(maxWidth: 80)
                Text("W")
                    .foregroundStyle(Color.textSecondary)
            }
        } header: {
            Text("Solar panels")
        } footer: {
            Text("All the panels together. Sally turns the sun forecast into watt hours with this, and learns from the controller how much they really give: about \(Int((power.array.yieldShare * 100).rounded()))% of their rating so far.")
        }
        .listRowBackground(Color.panel)
    }

    // MARK: Saving

    private func load() {
        guard !loaded else { return }
        loaded = true
        victronKey = power.victronKey ?? ""
        accessKey = power.ecoFlowAccessKey ?? ""
        secretKey = power.ecoFlowSecretKey ?? ""
        watts = String(Int(power.array.ratedWatts))
    }

    /// Saves what was being edited in `field` (everything when nil) once it is left.
    private func commit(_ field: Field?) {
        switch field {
        case .victron:
            commitVictron()
        case .access, .secret:
            commitEcoFlow()
        case .watts:
            commitWatts()
        case nil:
            commitVictron()
            commitEcoFlow()
            commitWatts()
        }
    }

    private func commitVictron() {
        let trimmed = victronKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != (power.victronKey ?? "") else { return }
        // Only a whole key, or nothing: a half-typed key is left in the field to finish.
        if trimmed.isEmpty || VictronReadout.key(hex: trimmed) != nil {
            power.setVictronKey(trimmed.isEmpty ? nil : trimmed)
        }
    }

    private func commitEcoFlow() {
        let access = accessKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard access != (power.ecoFlowAccessKey ?? "") || secret != (power.ecoFlowSecretKey ?? "") else { return }
        // Both or neither.
        if access.isEmpty && secret.isEmpty {
            power.setEcoFlowKeys(access: nil, secret: nil)
        } else if !access.isEmpty && !secret.isEmpty {
            power.setEcoFlowKeys(access: access, secret: secret)
        }
    }

    private func commitWatts() {
        if let value = Double(watts), value >= 10, value <= 5000 {
            power.setRatedWatts(value)
        } else {
            watts = String(Int(power.array.ratedWatts))
        }
    }
}

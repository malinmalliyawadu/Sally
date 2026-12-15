import SallyCore
import SwiftUI
import UIKit

/// Settings > Trip log: the switch, what the location permission allows in plain words, the
/// way to iOS Settings when that is the only fix, and deleting the log.
///
/// The log is automatic: with it on, Sally notes each night herself through visit
/// monitoring, which needs the Always location permission (`TripRecorder`). It is stored only
/// on this iPhone.
struct TripLogSettings: View {
    private var log: TripLog { .shared }
    private var recorder: TripRecorder { .shared }
    @Environment(\.openURL) private var openURL
    @State private var confirmingDelete = false

    var body: some View {
        Section {
            Toggle("Keep the trip log", isOn: Binding(
                get: { recorder.isOn },
                set: { on in
                    Haptics.select()
                    if on { log.turnOn() } else { log.turnOff() }
                }
            ))
            .tint(Color.bush)
            if let status {
                Label {
                    Text(status.text)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: status.symbol)
                        .foregroundStyle(status.isGood ? Color.textGood : Color.textSecondary)
                }
                .font(.subheadline)
                .foregroundStyle(Color.textPrimary)
                .accessibilityElement(children: .combine)
            }
            if let fix = status?.fix {
                Button(fix.title) {
                    switch fix {
                    case .askAgain: log.turnOn()
                    case .openSettings: openSettings()
                    }
                }
            }
            if log.nightCount > 0 || !log.stays.isEmpty {
                Button("Delete the log", role: .destructive) { confirmingDelete = true }
            }
        } header: {
            Text("Trip log")
        } footer: {
            Text("Sally notes where you stay each night by herself, using Always location. The log is kept only on this iPhone.")
        }
        .listRowBackground(Color.panel)
        .confirmationDialog(
            "Delete the trip log?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete \(nightsWords)", role: .destructive) {
                Haptics.commit()
                log.eraseTrip()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every stay and the trail between them go. This cannot be undone. Sally keeps noting nights from now if the log is on.")
        }
    }

    private var nightsWords: String {
        log.nightCount == 1 ? "1 night" : "\(log.nightCount.formatted()) nights"
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    /// What the permission allows, as one plain sentence, and the one fix when there is one.
    private struct Status {
        enum Fix {
            case askAgain
            case openSettings

            var title: String {
                switch self {
                case .askAgain: "Allow Always"
                case .openSettings: "Open iOS Settings"
                }
            }
        }

        let text: String
        let symbol: String
        var isGood = false
        var fix: Fix?
    }

    private var status: Status? {
        switch recorder.state {
        case .off:
            return nil
        case .asking:
            return Status(text: "Waiting for your answer to the location question.", symbol: "location")
        case .needsAlways(let canAsk):
            return Status(
                text: canAsk
                    ? "Location is allowed only while Sally is open, so nights are not noted yet."
                    : "Location is allowed only while Sally is open, so nights are not noted. Choose Always in iOS Settings, under Location.",
                symbol: "location.slash",
                fix: canAsk ? .askAgain : .openSettings
            )
        case .recording:
            return Status(text: recordingText, symbol: "checkmark.circle.fill", isGood: true)
        case .needsPrecise:
            return Status(
                text: "Precise Location is off, so stays could be kilometres out. Turn it on in iOS Settings, under Location.",
                symbol: "location.slash",
                fix: .openSettings
            )
        case .denied:
            return Status(
                text: "Location is off for Sally, so nights are not noted. Turn it on in iOS Settings, under Location.",
                symbol: "location.slash",
                fix: .openSettings
            )
        case .restricted:
            return Status(text: "Location is blocked on this iPhone by a profile or Screen Time, so nights are not noted.", symbol: "lock")
        }
    }

    private var recordingText: String {
        let nights = log.nightCount
        let noted = nights == 0 ? "No nights noted yet" : "\(nightsWords) noted"
        guard let since = recorder.recordingSince else { return "Noting your nights. \(noted)." }
        return "Noting your nights since \(since.formatted(.dateTime.day().month(.wide))). \(noted)."
    }
}

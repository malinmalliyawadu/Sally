import SwiftUI
import UIKit

/// The first poster on an empty wall: blank paper that says what will go there, and the
/// switch that turns the trip log on, with what it needs in one honest line.
struct BlankPoster: View {
    let state: TripRecorder.State
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            PosterTitle("Your first night goes here", width: width - (WallLayout.border + Space.lg) * 2, maxSize: 56)
                .foregroundStyle(Color.keyInk)
            TripLogControl(state: state, onPaper: true)
        }
        .padding(Space.lg)
        .frame(width: width - WallLayout.border * 2, alignment: .leading)
        .background(Color.paper)
        .overlay {
            Rectangle()
                .strokeBorder(Color.paperRule, style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                .padding(WallLayout.border)
        }
        .padding(WallLayout.border)
        .background(Color.paper)
    }
}

/// When there are stays but nights are not being noted: the same control on a paper panel
/// above the wall.
struct TripLogNotice: View {
    let state: TripRecorder.State

    var body: some View {
        Panel(.paper) {
            TripLogControl(state: state, onPaper: true)
        }
    }
}

/// The switch, what the permission allows in one line, and the one fix when there is one.
/// The words match Settings > Trip log.
struct TripLogControl: View {
    let state: TripRecorder.State
    var onPaper = true

    @Environment(\.openURL) private var openURL
    private var log: TripLog { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Toggle(isOn: Binding(get: { isOn }, set: { on in
                Haptics.select()
                if on { log.turnOn() } else { log.turnOff() }
            })) {
                Text("Keep the trip log")
                    .lettering(.legend)
                    .foregroundStyle(Color.keyInk)
            }
            .tint(Color.bush)
            .disabled(state == .asking || state == .restricted)

            Text(line)
                .font(.subheadline)
                .foregroundStyle(Color.inkDim)
                .fixedSize(horizontal: false, vertical: true)

            if let fix {
                Button {
                    Haptics.tap()
                    switch fix {
                    case .askAgain: log.turnOn()
                    case .openSettings:
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } label: {
                    Text(fix.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.paper)
                        .padding(.horizontal, Space.lg)
                        .frame(minHeight: 48)
                        .background(Color.keyInk, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.pressable)
            }
        }
        .artTypeLimit()
    }

    private var isOn: Bool {
        switch state {
        case .off: false
        default: true
        }
    }

    private enum Fix {
        case askAgain
        case openSettings

        var title: String {
            switch self {
            case .askAgain: "Allow Always"
            case .openSettings: "Open iOS Settings"
            }
        }
    }

    private var fix: Fix? {
        switch state {
        case .needsAlways(let canAsk): canAsk ? .askAgain : .openSettings
        case .needsPrecise, .denied: .openSettings
        case .off, .asking, .recording, .restricted: nil
        }
    }

    private var line: String {
        switch state {
        case .off:
            "Sally notes where you sleep by herself. That needs location set to Always, and nothing leaves this iPhone."
        case .asking:
            "Waiting for your answer to the location question."
        case .needsAlways(let canAsk):
            canAsk
                ? "Location is allowed only while Sally is open, so nights are not noted yet."
                : "Location is allowed only while Sally is open, so nights are not noted. Choose Always in iOS Settings, under Location."
        case .recording:
            "Sally is noting your nights. Where you sleep tonight goes up here."
        case .needsPrecise:
            "Precise Location is off, so stays could be kilometres out. Turn it on in iOS Settings, under Location."
        case .denied:
            "Location is off for Sally, so nights are not noted. Turn it on in iOS Settings, under Location."
        case .restricted:
            "Location is blocked on this iPhone by a profile or Screen Time, so nights are not noted."
        }
    }
}

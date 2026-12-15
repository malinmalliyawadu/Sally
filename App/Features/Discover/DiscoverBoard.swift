import SallyCore
import SwiftUI

/// The brown board at the top of Discover: a tourist sign whose legend is the time of day
/// ("Worth a stop before dark", "Dark in 1 h 38 min"), then the few best things in reach.
/// Each row is a brown destination with a green distance plate bolted to it, which is also
/// its Go control.
struct DiscoverBoard: View {
    let snapshot: DiscoverSnapshot
    let now: Date
    var playsIntro: Bool
    var onIntroFinished: () -> Void
    let open: (Place) -> Void
    var onWiden: (() -> Void)?
    let zoom: Namespace.ID

    var body: some View {
        SignBoard(
            items: lines, sheeting: .brown, playsIntro: playsIntro, onIntroFinished: onIntroFinished
        ) { line in
            switch line {
            case .header:
                DiscoverBoardHeader(window: snapshot.window)
            case .pick(let pick):
                DiscoverBoardRow(pick: pick, window: snapshot.window, now: now) { open(pick.place) }
                    .matchedTransitionSource(id: pick.id, in: zoom)
            case .empty:
                DiscoverBoardEmpty(reach: snapshot.reach)
            }
        }
    }

    private var lines: [Line] {
        [.header] + (snapshot.board.isEmpty ? [.empty] : snapshot.board.map(Line.pick))
    }

    enum Line: Identifiable {
        case header
        case pick(DiscoverPick)
        case empty

        var id: String {
            switch self {
            case .header: "header"
            case .pick(let pick): pick.id
            case .empty: "empty"
            }
        }
    }
}

/// The board's legend: what the light allows. Large Overpass legend, the countdown under it.
private struct DiscoverBoardHeader: View {
    let window: DaylightWindow

    var body: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 3) {
                Text(window.headline)
                    .signFont(.heading)
                    .foregroundStyle(Color.signWhite)
                    .fixedSize(horizontal: false, vertical: true)
                Label(window.subline, systemImage: symbol)
                    .labelStyle(BoardFactStyle(wraps: true))
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 12)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var symbol: String {
        switch window.phase {
        case .day: "sun.max.fill"
        case .evening: "sun.horizon.fill"
        case .night: "moon.stars.fill"
        }
    }
}

/// One pick on the brown board: scenic tile, what it is, the name, then the facts that say
/// why (drive, walk time, drop, his list, the light), with the green distance plate trailing.
struct DiscoverBoardRow: View {
    let pick: DiscoverPick
    let window: DaylightWindow
    let now: Date
    let open: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(ETAService.self) private var eta
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// At the largest text sizes the plate moves under the words so the name keeps the width.
    private var isStacked: Bool { dynamicTypeSize >= .accessibility1 }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.xs))
        layout {
            Button(action: open) {
                HStack(alignment: .top, spacing: Space.sm) {
                    ScenicTile(symbol: pick.place.discoverySymbol, size: .md)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(pick.place.discoveryLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.signBrownLegendSecondary)
                        Text(pick.place.name)
                            .signFont(.legend)
                            .foregroundStyle(Color.signWhite)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Group {
                            if isStacked {
                                VStack(alignment: .leading, spacing: Space.xxs) { facts }
                            } else {
                                FlowLayout(spacing: Space.sm, lineSpacing: Space.xxs) { facts }
                            }
                        }
                        .padding(.top, 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 14)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows details")

            DistancePlate(meters: pick.hit.distanceMeters, placeName: pick.place.name) {
                Directions.open(pick.place)
            }
            .padding(.leading, isStacked ? ServiceTile.Size.md.side * 1.35 + Space.sm : 0)
            .padding(.bottom, isStacked ? 14 : 0)
        }
    }

    @ViewBuilder
    private var facts: some View {
        let drive = DiscoverDrive(eta.driveTime(to: pick.hit, from: model.origin), meters: pick.hit.distanceMeters)
        Label(drive.label, systemImage: drive.symbol)
            .labelStyle(BoardFactStyle(wraps: isStacked))
        if let fact = pick.place.discoveryFact {
            Label(fact, systemImage: factSymbol)
                .labelStyle(BoardFactStyle(wraps: isStacked))
        }
        if let light = DiscoverLight.boardLine(for: pick.hit, window: window, now: now) {
            Label(light.text, systemImage: light.symbol)
                .labelStyle(BoardFactStyle(wraps: isStacked))
        }
        if let note = pick.listNote {
            Label(note, systemImage: "flag.fill")
                .labelStyle(BoardFactStyle(wraps: isStacked))
        }
    }

    private var factSymbol: String {
        switch pick.place.kind {
        case .walk: "clock"
        case .waterfall: "arrow.down.to.line"
        default: "checkmark.circle"
        }
    }
}

/// A board with nothing in reach, even after widening: says so and where to look instead.
private struct DiscoverBoardEmpty: View {
    let reach: DiscoverReach

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Nothing listed \(reach.phrase)")
                .signFont(.legend)
                .foregroundStyle(Color.signWhite)
            Text("Plan around a town further along to see what is there.")
                .font(.subheadline)
                .foregroundStyle(Color.signBrownLegendSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Shown in the board's place while the picks are first worked out: a still, quiet board.
struct DiscoverBoardPlaceholder: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.board, style: .continuous)
        VStack(spacing: Space.sm) {
            Image(systemName: "binoculars.fill")
                .font(.system(size: 30, weight: .semibold))
            Text("Looking around")
                .signFont(.legend)
        }
        .foregroundStyle(Color.signBrownLegendSecondary)
        .frame(maxWidth: .infinity, minHeight: 360)
        .background(Color.signBrown, in: shape)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.concentric(Radius.board, inset: Radius.keylineInset), style: .continuous)
                .strokeBorder(Color.signWhite, lineWidth: Radius.keylineWidth)
                .padding(Radius.keylineInset)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Small icon-and-words facts on the brown board, in its secondary legend.
///
/// One line by default, for facts laid out in a `FlowLayout`; `wraps` lets the words run on
/// at the largest text sizes, where a fact stands on its own line.
struct BoardFactStyle: LabelStyle {
    var wraps = false

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.font(.caption.weight(.bold)).imageScale(.small)
            configuration.title.font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: wraps)
        }
        .foregroundStyle(Color.signBrownLegendSecondary)
        .lineLimit(wraps ? nil : 1)
    }
}

// MARK: - The drive

/// The drive to a thing worth seeing, in words. Many lookouts, caves and summits have no road
/// to them, and Maps then routes to the nearest road the long way round ("2 h 44" to a crater
/// lake 18 km away); remote back-country roads wind for hours too. When a Maps time is more
/// than three times the straight-line estimate and over half an hour, Sally says "2 h 44 by
/// road" with a winding-road pictogram, so the number reads as the long way round, which is
/// true either way, rather than as a quick hop.
struct DiscoverDrive: Hashable {
    let label: String
    let symbol: String

    init(_ drive: DriveTime, meters: Double) {
        let estimate = DriveTime.estimate(meters: meters).minutes
        if !drive.isApproximate, drive.minutes > 30, drive.minutes > estimate * 3 {
            label = "\(Format.duration(minutes: drive.minutes)) by road"
            symbol = "point.topleft.down.to.point.bottomright.curvepath"
        } else {
            label = drive.label
            symbol = "car.fill"
        }
    }
}

// MARK: - The light, in words

/// What the time of day means for one place, said plainly and only when the sun tables can
/// back it: when a walk gets you back, when the sun sets over a lookout or a beach.
nonisolated enum DiscoverLight {
    struct Line: Hashable {
        let text: String
        let symbol: String
    }

    /// One line for a board row, or nil.
    ///
    /// - Walks, in the evening: "Back by 6:10 pm", from now plus the drive there, the walk,
    ///   and the walk back on a one-way track.
    /// - Viewpoints and beaches, within three hours of sunset: "Sunset 8:36 pm".
    static func boardLine(for hit: PlaceHit, window: DaylightWindow, now: Date) -> Line? {
        guard window.phase != .night, let sun = window.sun else { return nil }
        let place = hit.place
        if place.kind == .walk, window.phase == .evening, let minutes = place.walkMinutesThereAndBack {
            let drive = Geo.roughDriveMinutes(distanceMeters: hit.distanceMeters)
            let back = now.addingTimeInterval(Double(minutes + drive) * 60)
            return Line(text: "Back by \(Format.time(back))", symbol: "arrow.uturn.backward")
        }
        if place.kind == .viewpoint || place.kind == .beach {
            let untilSunset = sun.sunset.timeIntervalSince(now)
            if untilSunset > 0, untilSunset < 3 * 3600 {
                return Line(text: "Sunset \(Format.time(sun.sunset))", symbol: "sun.horizon.fill")
            }
        }
        return nil
    }
}

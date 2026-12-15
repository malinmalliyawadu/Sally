import SallyCore
import SwiftUI

/// The wall of posters, newest first, laid out like prints pinned up in a van: two columns of
/// different heights, tonight's stay across the whole width at the top, and a long stay given
/// a wide print of its own. Where nights went unrecorded, the wall breaks for one plain line.
struct TripWall: View {
    let stays: [TripLog.Stay]
    let width: CGFloat
    let now: Date
    let namespace: Namespace.ID
    let open: (TripLog.Stay) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: WallLayout.gap) {
            ForEach(WallLayout.pieces(stays, width: width)) { piece in
                switch piece.kind {
                case .wide(let tile):
                    poster(tile)
                case .columns(let left, let right):
                    HStack(alignment: .top, spacing: WallLayout.gap) {
                        column(left)
                        column(right)
                    }
                case .gap(let nights):
                    UnrecordedLine(nights: nights)
                }
            }
        }
    }

    private func column(_ tiles: [WallLayout.Tile]) -> some View {
        LazyVStack(spacing: WallLayout.gap) {
            ForEach(tiles) { poster($0) }
        }
        .frame(width: WallLayout.columnWidth(width), alignment: .top)
    }

    private func poster(_ tile: WallLayout.Tile) -> some View {
        StayPoster(stay: tile.stay, artSize: tile.artSize, now: now) { open(tile.stay) }
            .matchedTransitionSource(id: tile.stay.id, in: namespace)
    }
}

/// Where each poster goes, worked out once from the stays and the width. Pure, so the wall
/// never measures itself.
enum WallLayout {
    /// Between posters.
    static let gap: CGFloat = 14
    /// The paper round each print.
    static let border: CGFloat = 6

    struct Tile: Identifiable, Hashable {
        let stay: TripLog.Stay
        /// The art inside the paper border.
        let artSize: CGSize
        var id: String { stay.id }
    }

    struct Piece: Identifiable {
        enum Kind {
            case wide(Tile)
            case columns([Tile], [Tile])
            case gap(Int)
        }

        let id: String
        let kind: Kind
    }

    static func columnWidth(_ width: CGFloat) -> CGFloat {
        ((width - gap) / 2).rounded(.down)
    }

    static func pieces(_ stays: [TripLog.Stay], width: CGFloat) -> [Piece] {
        let column = columnWidth(width)
        let art = column - border * 2
        var pieces: [Piece] = []
        var left: [Tile] = [], right: [Tile] = []
        var leftHeight: CGFloat = 0, rightHeight: CGFloat = 0

        func closeColumns() {
            guard !left.isEmpty || !right.isEmpty else { return }
            balance(&left, &right, art: art)
            pieces.append(Piece(id: "cols-" + (left.first ?? right.first!).id, kind: .columns(left, right)))
            left = []; right = []
            leftHeight = 0; rightHeight = 0
        }

        for stay in stays {
            if isWide(stay) {
                closeColumns()
                let artWidth = width - border * 2
                let ratio: CGFloat = stay.isTonight ? 1.0 : 0.72
                pieces.append(Piece(id: stay.id, kind: .wide(Tile(stay: stay, artSize: CGSize(width: artWidth, height: (artWidth * ratio).rounded())))))
            } else {
                let tile = Tile(stay: stay, artSize: CGSize(width: art, height: (art * ratio(stay)).rounded()))
                if leftHeight <= rightHeight {
                    left.append(tile)
                    leftHeight += tile.artSize.height + border * 2 + gap
                } else {
                    right.append(tile)
                    rightHeight += tile.artSize.height + border * 2 + gap
                }
            }
            if stay.unrecordedNightsBefore > 0 {
                closeColumns()
                pieces.append(Piece(id: "gap-" + stay.id, kind: .gap(stay.unrecordedNightsBefore)))
            }
        }
        closeColumns()
        return pieces
    }

    /// Tonight leads across the wall; a stay of four nights or more gets a wide print.
    private static func isWide(_ stay: TripLog.Stay) -> Bool {
        stay.isTonight || stay.nights >= 4
    }

    /// Height over width: longer stays get taller prints, and one-night stops vary so the
    /// wall never settles into a grid.
    private static func ratio(_ stay: TripLog.Stay) -> CGFloat {
        switch stay.nights {
        case 1: [1.18, 1.32, 1.24][stay.firstNight.index % 3]
        case 2: 1.46
        default: 1.6
        }
    }

    /// Evens out the bottoms of the two columns before the wall breaks, by stretching the
    /// last print of the short column and trimming the last of the long one, within limits.
    private static func balance(_ left: inout [Tile], _ right: inout [Tile], art: CGFloat) {
        guard !left.isEmpty, !right.isEmpty else { return }
        func total(_ tiles: [Tile]) -> CGFloat { tiles.reduce(0) { $0 + $1.artSize.height } + CGFloat(tiles.count) * (border * 2 + gap) }
        let difference = total(left) - total(right)
        guard abs(difference) >= 1 else { return }
        func resize(_ tiles: inout [Tile], by delta: CGFloat) -> CGFloat {
            guard let last = tiles.last else { return 0 }
            let height = min(max(last.artSize.height + delta, art * 1.05), art * 1.95).rounded()
            tiles[tiles.count - 1] = Tile(stay: last.stay, artSize: CGSize(width: last.artSize.width, height: height))
            return height - last.artSize.height
        }
        if difference > 0 {
            let grown = resize(&right, by: difference / 2)
            _ = resize(&left, by: -(difference - grown))
            let remaining = total(left) - total(right)
            if remaining > 0 { _ = resize(&right, by: remaining) }
        } else {
            let grown = resize(&left, by: -difference / 2)
            _ = resize(&right, by: -(-difference - grown))
            let remaining = total(right) - total(left)
            if remaining > 0 { _ = resize(&left, by: remaining) }
        }
    }
}

/// A print on the wall: the land where he slept, in the light of the evening he got there,
/// in a paper border, with the name big on its sky and the nights quietly under it.
struct StayPoster: View {
    let stay: TripLog.Stay
    let artSize: CGSize
    let now: Date
    let action: () -> Void

    var body: some View {
        let light = stay.light
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                StayArtwork(subject: stay.posterSubject, light: light, size: artSize)
                lettering(light: light)
            }
            .frame(width: artSize.width, height: artSize.height)
            .padding(WallLayout.border)
            .background(Color.paper)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText))
        .accessibilityHint("Opens the stay")
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        "\(stay.name.isEmpty ? "A stay" : stay.name), \(TripText.nightsAndDates(stay, now: now)), \(stay.nightsLabel)"
    }

    private func lettering(light: LandLight) -> some View {
        let inset: CGFloat = artSize.width > 300 ? Space.md : 10
        let width = artSize.width - inset * 2
        let zone = artSize.height * LandLight.titleZoneBottom(horizon: StayArtwork.horizon)
        let datesHeight: CGFloat = artSize.width > 300 ? 22 : 18
        let available = zone - inset - datesHeight - 2
        let cap: CGFloat = artSize.width > 300 ? 76 : 44
        let fit = Self.fit(stay.name, width: width, height: available, cap: cap)
        return VStack(alignment: .leading, spacing: 2) {
            if !stay.name.isEmpty {
                PosterTitle(stay.name, width: width, maxSize: fit.size, maxLines: fit.lines)
                    .foregroundStyle(light.titleInk)
            }
            Text(TripText.nightsAndDates(stay, now: now))
                .font(artSize.width > 300 ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                .foregroundStyle(light.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.top, inset - 2)
        .padding(.horizontal, inset)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// The largest setting of the name, on one line or two, that fits the sky.
    static func fit(_ name: String, width: CGFloat, height: CGFloat, cap: CGFloat) -> (size: CGFloat, lines: Int) {
        let one = PosterFit.fit(name, width: width, maxSize: min(cap, height / PosterFit.leading), maxLines: 1)
        let two = PosterFit.fit(name, width: width, maxSize: min(cap, height / (2 * PosterFit.leading)), maxLines: 2)
        return two.size > one.size * 1.12 ? (two.size, 2) : (one.size, 1)
    }
}

/// Nights with nothing recorded, said plainly between the prints.
struct UnrecordedLine: View {
    let nights: Int

    var body: some View {
        HStack(spacing: Space.sm) {
            rule
            Text(TripText.unrecorded(nights))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.paperDim)
                .fixedSize()
            rule
        }
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }

    private var rule: some View {
        Rectangle().fill(Color.keyInkRule).frame(height: 1)
    }
}

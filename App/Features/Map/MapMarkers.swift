import SallyCore
import SwiftUI
import simd
import UIKit

/// How a marker is printed. Every one is a flat spot on a short pin standing on the land.
enum MarkerStyle: Hashable {
    /// One of the ranked few with a card.
    case ranked
    /// Everything else in view: smaller and quieter.
    case field
    /// The card in front: flame, and larger.
    case selected

    var diameter: CGFloat {
        switch self {
        case .ranked: 34
        case .field: 24
        case .selected: 46
        }
    }

    var glyph: CGFloat {
        switch self {
        case .ranked: 15
        case .field: 11
        case .selected: 20
        }
    }

    var stem: CGFloat {
        switch self {
        case .ranked: 9
        case .field: 5
        case .selected: 12
        }
    }

    static func clusterDiameter(_ count: Int) -> CGFloat {
        count < 10 ? 28 : count < 100 ? 32 : 38
    }
}

/// Where everything on the land falls on screen for one camera frame, back to front. Worked
/// out on every frame the camera moves; nothing here allocates per marker beyond the array.
struct MarkerLayout {
    struct Item {
        let marker: MapMarker
        let style: MarkerStyle
        /// A camp after dark: a lamp.
        let isLamp: Bool
        /// The point on the land the pin stands on.
        let ground: CGPoint
        /// The spot itself; stepped aside from its pin when spots would overlap.
        var disc: CGRect
        let depth: Double
        /// Order in which its name may be shown; nil for no name.
        let labelRank: Int?

        var symbolTag: String {
            if marker.isCluster { return "c:\(marker.count):\(isLamp)" }
            return "m:\(marker.spot.symbol):\(style):\(isLamp)"
        }

        var stemColor: Color { isLamp ? .sunlight : .keyInk }
    }

    /// Back to front: the field, then the ranked, then the selected one on top.
    var items: [Item] = []
    /// Where he is, when on screen: the bottom centre of the van.
    var van: CGPoint?

    static let empty = MarkerLayout()

    static func make(
        spots: MapSpots, cards: [MapSpot], selectedID: String?, origin: Coordinate?, lamps: Bool,
        labelOrder: [String], hiddenAbove: CGFloat, projection: LandMapProjection
    ) -> MarkerLayout {
        guard let frame = projection.frame else { return .empty }
        var layout = MarkerLayout()
        let labelIndex = Dictionary(labelOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })

        func place(_ marker: MapMarker, _ style: MarkerStyle) -> Item? {
            let coordinate = marker.coordinate
            guard let ground = projection.point(for: coordinate) else { return nil }
            let g = LandGrid.point(coordinate)
            let z = max(projection.field.height(g), 0) * frame.zScale
            let depth = frame.screen(SIMD3(g.x, g.y, z))?.w ?? 0
            let d = marker.isCluster ? MarkerStyle.clusterDiameter(marker.count) : style.diameter
            let center = CGPoint(x: ground.x, y: ground.y - style.stem - d / 2)
            let disc = CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
            // Nothing stands under the status bar and the lens bar: the top stays clean.
            guard disc.minY > hiddenAbove else { return nil }
            let lamp = lamps && marker.spot.isCamp
            let rank = marker.isCluster ? nil : (style == .selected ? -1 : labelIndex[marker.id])
            return Item(marker: marker, style: style, isLamp: lamp, ground: ground, disc: disc, depth: depth, labelRank: rank)
        }

        var ranked: [Item] = []
        var selected: Item?
        for spot in cards {
            let marker = MapMarker(spot: spot, count: 1)
            if spot.id == selectedID {
                selected = place(marker, .selected)
            } else if let item = place(marker, .ranked) {
                ranked.append(item)
            }
        }
        ranked.sort { $0.depth > $1.depth }
        let van = origin.flatMap { projection.point(for: $0) }
        // The one in front never hides him: close to the van, its pin grows until it stands clear.
        if var item = selected, let van {
            let clear = MarkerCanvas.vanRect(van).insetBy(dx: -8, dy: -8)
            if item.disc.intersects(clear) {
                item.disc = item.disc.offsetBy(dx: 0, dy: clear.minY - item.disc.maxY)
                selected = item
            }
        }
        fanOut(&ranked, around: selected, van: van)

        // The field was clustered for the span it was fetched at; as the view widens, spots
        // that now touch fold into the bigger one, and spots under a card's spot step aside.
        let blockers = (ranked + (selected.map { [$0] } ?? [])).map(\.disc)
        var kept: [(marker: MapMarker, count: Int)] = []
        var keptDiscs: [CGRect] = []
        for item in spots.field.compactMap({ place($0, .field) }).sorted(by: { $0.marker.count > $1.marker.count }) {
            if blockers.contains(where: { $0.intersects(item.disc) }) { continue }
            if let i = keptDiscs.firstIndex(where: { $0.insetBy(dx: -2, dy: -2).intersects(item.disc) }) {
                kept[i].count += item.marker.count
                continue
            }
            kept.append((item.marker, item.marker.count))
            keptDiscs.append(item.disc)
        }
        var field = kept.compactMap { entry in
            place(MapMarker(spot: entry.marker.spot, count: entry.count, at: entry.marker.coordinate), .field)
        }
        field.sort { $0.depth > $1.depth }
        layout.van = van
        layout.items = field + ranked + (selected.map { [$0] } ?? [])
        return layout
    }

    /// Steps the card spots apart where they would overlap each other, the one in front or the
    /// van: a small fan-out, each pin still standing on its true point. The one in front and
    /// the van stay put.
    private static func fanOut(_ items: inout [Item], around selected: Item?, van: CGPoint?) {
        guard !items.isEmpty else { return }
        let gap: CGFloat = 4
        let maxStep: CGFloat = 48
        var fixed: [(center: CGPoint, radius: CGFloat)] = []
        if let selected { fixed.append((CGPoint(x: selected.disc.midX, y: selected.disc.midY), selected.disc.width / 2)) }
        if let van {
            let r = MarkerCanvas.vanRect(van)
            fixed.append((CGPoint(x: r.midX, y: r.midY), r.width / 2))
        }
        let home = items.map { CGPoint(x: $0.disc.midX, y: $0.disc.midY) }
        var centers = home
        let radii = items.map { $0.disc.width / 2 }
        func push(_ a: CGPoint, from b: CGPoint, by amount: CGFloat, seed: Int) -> CGPoint {
            var dx = a.x - b.x, dy = a.y - b.y
            var d = hypot(dx, dy)
            if d < 0.5 {
                // Straight on top: fan out to alternate sides, slightly upward.
                dx = seed % 2 == 0 ? 1 : -1
                dy = -0.4
                d = hypot(dx, dy)
            }
            return CGPoint(x: a.x + dx / d * amount, y: a.y + dy / d * amount)
        }
        for _ in 0..<10 {
            var moved = false
            for i in centers.indices {
                for f in fixed {
                    let need = radii[i] + f.radius + gap - hypot(centers[i].x - f.center.x, centers[i].y - f.center.y)
                    if need > 0.5 { centers[i] = push(centers[i], from: f.center, by: need, seed: i); moved = true }
                }
                for j in centers.indices where j > i {
                    let need = radii[i] + radii[j] + gap - hypot(centers[i].x - centers[j].x, centers[i].y - centers[j].y)
                    if need > 0.5 {
                        centers[i] = push(centers[i], from: centers[j], by: need / 2, seed: i)
                        centers[j] = push(centers[j], from: centers[i], by: need / 2, seed: j + 1)
                        moved = true
                    }
                }
            }
            for i in centers.indices {
                // Never wander far from the pin.
                let dx = centers[i].x - home[i].x, dy = centers[i].y - home[i].y
                let d = hypot(dx, dy)
                if d > maxStep { centers[i] = CGPoint(x: home[i].x + dx / d * maxStep, y: home[i].y + dy / d * maxStep) }
            }
            if !moved { break }
        }
        for i in items.indices {
            items[i].disc = items[i].disc.offsetBy(dx: centers[i].x - home[i].x, dy: centers[i].y - home[i].y)
        }
    }

    /// The marker under a finger: the frontmost whose spot, grown to a 44 pt target, holds it.
    func hit(_ point: CGPoint) -> Item? {
        items.last { item in
            let grow = max(0, (HitTarget.minimum - item.disc.width) / 2)
            return item.disc.insetBy(dx: -grow, dy: -grow).contains(point)
        }
    }
}

/// The marker layer: one Canvas over the land, never hit-tested (the map underneath keeps every
/// gesture; taps are answered by `MarkerLayout.hit`). Spots and names are Canvas symbols, so
/// SwiftUI renders each kind once and a camera frame only moves them.
struct MarkerCanvas: View {
    let layout: MarkerLayout
    /// The names that may be shown, by spot id.
    let names: [String: String]
    /// Where names must not go: under the lens bar, the buttons and the cards.
    let keepOut: [CGRect]

    /// Names shown at most at once, besides the selected one.
    static let nameLimit = 6

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            draw(&context, size: size)
        } symbols: {
            ForEach(symbolTags, id: \.self) { tag in
                symbolView(tag).tag(tag)
            }
            ForEach(labelled, id: \.self) { id in
                NameLabel(text: names[id] ?? "", lines: 1).tag("l1:\(id)")
                NameLabel(text: names[id] ?? "", lines: 2).tag("l2:\(id)")
            }
            if let id = frontID {
                // The one in front is never cut: wrapped evenly, as many lines as it takes.
                NameLabel(text: names[id] ?? "", lines: 0).tag("lw:\(id)")
            }
            SprinterMark(width: 42).tag("van")
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var symbolTags: [String] {
        var seen = Set<String>()
        return layout.items.compactMap { seen.insert($0.symbolTag).inserted ? $0.symbolTag : nil }
    }

    private var frontID: String? {
        layout.items.last { $0.style == .selected && !$0.marker.isCluster }?.marker.id
    }

    private var labelled: [String] {
        layout.items.compactMap { $0.labelRank != nil ? $0.marker.id : nil }
    }

    @ViewBuilder
    private func symbolView(_ tag: String) -> some View {
        if let item = layout.items.first(where: { $0.symbolTag == tag }) {
            MarkerSpot(marker: item.marker, style: item.style, isLamp: item.isLamp)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        var taken: [CGRect] = keepOut
        var placed: [CGRect] = []
        for item in layout.items {
            taken.append(item.disc.insetBy(dx: -3, dy: -3))
        }
        if let van = layout.van { taken.append(Self.vanRect(van)) }

        // Back to front: field spots, ranked spots, the selected one's pin, the van, the
        // selected one.
        var vanDrawn = false
        for item in layout.items {
            let stem = Path { p in
                p.move(to: CGPoint(x: item.disc.midX, y: item.disc.maxY - 1))
                p.addLine(to: item.ground)
            }
            context.stroke(stem, with: .color(item.stemColor), lineWidth: 2)
            context.fill(Path(ellipseIn: CGRect(x: item.ground.x - 2, y: item.ground.y - 2, width: 4, height: 4)),
                         with: .color(item.stemColor))
            if !vanDrawn, item.style == .selected, let van = layout.van {
                drawVan(&context, at: van)
                vanDrawn = true
            }
            if let symbol = context.resolveSymbol(id: item.symbolTag) {
                context.draw(symbol, at: CGPoint(x: item.disc.midX, y: item.disc.midY), anchor: .center)
            }
        }
        if !vanDrawn, let van = layout.van { drawVan(&context, at: van) }

        // Names, most wanted first, each where it fits without covering another spot or name:
        // on one line when there is room, else on two. The one in front always has its name,
        // over other spots only when nothing else fits; a spot hidden behind it has none.
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
        let wanted = layout.items.filter { $0.labelRank != nil }.sorted { $0.labelRank! < $1.labelRank! }
        let front = layout.items.last { $0.style == .selected }?.disc
        var shown = 0
        for item in wanted {
            let isFront = item.style == .selected
            if !isFront && shown >= Self.nameLimit { break }
            if !isFront, let front, front.intersects(item.disc) { continue }
            let d = item.disc
            let own = d.insetBy(dx: -3, dy: -3)
            let id = item.marker.id
            let tags = isFront
                ? (NameLabel.fitsOneLine(names[id] ?? "") ? ["l1:\(id)", "lw:\(id)"] : ["lw:\(id)"])
                : ["l1:\(id)", "l2:\(id)"]
            let labels = tags.compactMap { context.resolveSymbol(id: $0) }
            func candidates(_ s: CGSize) -> [CGRect] {
                [
                    CGRect(x: d.maxX + 5, y: d.midY - s.height / 2, width: s.width, height: s.height),
                    CGRect(x: d.minX - 5 - s.width, y: d.midY - s.height / 2, width: s.width, height: s.height),
                    CGRect(x: d.midX - s.width / 2, y: d.minY - 5 - s.height, width: s.width, height: s.height),
                    CGRect(x: d.minX, y: d.minY - 5 - s.height, width: s.width, height: s.height),
                    CGRect(x: d.maxX - s.width, y: d.minY - 5 - s.height, width: s.width, height: s.height),
                    CGRect(x: d.maxX + 5, y: d.minY - s.height, width: s.width, height: s.height),
                    CGRect(x: d.minX - 5 - s.width, y: d.minY - s.height, width: s.width, height: s.height),
                    CGRect(x: d.midX - s.width / 2, y: d.maxY + 5, width: s.width, height: s.height),
                ]
            }
            func spot(avoiding avoid: [CGRect]) -> (GraphicsContext.ResolvedSymbol, CGRect)? {
                for label in labels {
                    if let rect = candidates(label.size).first(where: { r in
                        bounds.contains(r) && !avoid.contains { $0 != own && $0.intersects(r) }
                    }) { return (label, rect) }
                }
                return nil
            }
            // For the one in front when nothing is clear: clear of the chrome and other names,
            // over as little of the other spots as can be.
            func leastCovering() -> (GraphicsContext.ResolvedSymbol, CGRect)? {
                guard let label = labels.last else { return nil }
                let hard = keepOut + placed
                let discs = layout.items.map(\.disc)
                return candidates(label.size)
                    .filter { r in bounds.contains(r) && !hard.contains { $0.intersects(r) } }
                    .min { a, b in
                        discs.reduce(0) { $0 + area($1.intersection(a)) } < discs.reduce(0) { $0 + area($1.intersection(b)) }
                    }
                    .map { (label, $0) }
            }
            guard let (label, rect) = spot(avoiding: taken) ?? (isFront ? leastCovering() : nil)
            else { continue }
            context.draw(label, in: rect)
            taken.append(rect.insetBy(dx: -2, dy: -2))
            placed.append(rect.insetBy(dx: -2, dy: -2))
            if !isFront { shown += 1 }
        }
    }

    private func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }

    private func drawVan(_ context: inout GraphicsContext, at point: CGPoint) {
        guard let van = context.resolveSymbol(id: "van") else { return }
        context.draw(van, at: point, anchor: .bottom)
    }

    static func vanRect(_ ground: CGPoint) -> CGRect {
        CGRect(x: ground.x - 21, y: ground.y - 20, width: 42, height: 20)
    }
}

/// A spot as printed: an ink disc with a paper ring and a paper pictogram; flame when it is
/// the one in front; after dark a camp is a sunlight lamp with a glow ring of its own light.
/// A cluster is a disc with its count.
struct MarkerSpot: View {
    let marker: MapMarker
    let style: MarkerStyle
    let isLamp: Bool

    var body: some View {
        let d = marker.isCluster ? MarkerStyle.clusterDiameter(marker.count) : style.diameter
        ZStack {
            if isLamp {
                Circle().fill(Color.sunlight.opacity(0.3)).frame(width: d + 14, height: d + 14)
            }
            Circle().fill(ring).frame(width: d, height: d)
            Circle().fill(fill).frame(width: d - 4, height: d - 4)
            if marker.isCluster {
                Text(marker.count < 1000 ? "\(marker.count)" : "999+")
                    .font(Font(LetteringCache.ctFont(weight: 800, size: marker.count < 100 ? 13 : 12)))
                    .foregroundStyle(glyphColor)
            } else {
                Image(systemName: marker.spot.symbol)
                    .font(.system(size: style.glyph, weight: .bold))
                    .foregroundStyle(glyphColor)
            }
        }
        .frame(width: d + (isLamp ? 14 : 0), height: d + (isLamp ? 14 : 0))
    }

    private var fill: Color {
        if style == .selected && !marker.isCluster { return .flame }
        return isLamp ? .sunlight : .keyInk
    }

    private var ring: Color { isLamp && style != .selected ? .keyInk : .paper }

    private var glyphColor: Color {
        if style == .selected && !marker.isCluster { return .paper }
        return isLamp ? .keyInk : .paper
    }
}

/// A name on the land: paper on a small solid ink plate, so it reads on every ink by day and
/// by night without shadows or glows.
private struct NameLabel: View {
    let text: String
    /// One line, as wide as the name (up to a limit), or two lines wrapped narrower.
    let lines: Int

    private static let oneLineWidth: CGFloat = 240
    private static let twoLineWidth: CGFloat = 190
    private static let font: UIFont = {
        let base = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
        return UIFont.systemFont(ofSize: base.pointSize, weight: .semibold)
    }()

    static func fitsOneLine(_ text: String) -> Bool {
        natural(text) <= oneLineWidth
    }

    private static func natural(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    var body: some View {
        // A symbol is laid out at its ideal size, so the width is measured here and the text
        // wraps and truncates inside it. `lines` 0 wraps evenly and never cuts.
        let natural = Self.natural(text)
        // Wrapped names are balanced: about half the name to a line.
        let limit = switch lines {
        case 1: min(natural, Self.oneLineWidth)
        case 0: min(natural, max(ceil(natural / 2) + 18, 120), Self.oneLineWidth)
        default: min(natural, max(ceil(natural / 2) + 18, 120), Self.twoLineWidth)
        }
        WrapWithin(limit: limit) {
            Text(text)
                .font(Font(Self.font))
                .foregroundStyle(Color.paper)
                .lineLimit(lines == 0 ? nil : lines)
                .multilineTextAlignment(.leading)
                .truncationMode(.tail)
        }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.keyInk, in: .rect(cornerRadius: Radius.plate, style: .continuous))
    }
}

/// Lays its one child out at `limit` wide and takes the size the child really uses: a wrapped
/// name's plate hugs its longest line. (A Canvas symbol is laid out at its ideal size, which
/// for text is one long line.)
private struct WrapWithin: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: limit, height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

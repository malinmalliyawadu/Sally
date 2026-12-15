import SwiftUI

/// The green sign board: flat green sheeting, a white keyline inset from the edge with its own
/// concentric radius, and destinations stacked with white rules between them. This is where
/// Sally spends its boldness; there is one per screen at most.
///
/// `sheeting: .brown` cuts the same board from scenic and DOC brown, for Discover (see
/// `ScenicSigns.swift` for how brown, green and blue share a screen).
///
/// Pass `playsIntro: true` the first time the board appears: the panel settles, rows arrive
/// staggered 40 ms apart, then one headlight sweep crosses the sheeting. Under Reduce Motion
/// the board crossfades in with no stagger and no sweep. `onIntroFinished` fires once either
/// way, so the caller can remember not to play it again.
///
/// ```swift
/// SignBoard(items: essentials, playsIntro: !model.introPlayed, onIntroFinished: { ... }) { item in
///     SignBoardRow(symbol: ..., label: ..., name: ..., meters: ..., onOpen: ..., onGo: ...)
/// }
/// ```
struct SignBoard<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Green for direction and distance (the default), brown for scenic and DOC.
    var sheeting: SignSheeting = .green
    var playsIntro: Bool = false
    var onIntroFinished: (() -> Void)?
    @ViewBuilder let row: (Item) -> Row

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var sweepTrigger = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.board, style: .continuous)
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(sheeting.rule)
                        .frame(height: 1.5)
                        .opacity(revealed ? 1 : 0)
                        .animation(rowAnimation(index), value: revealed)
                }
                row(item)
                    .opacity(revealed ? 1 : 0)
                    .offset(y: revealed || reduceMotion ? 0 : 10)
                    .animation(rowAnimation(index), value: revealed)
            }
        }
        .padding(.horizontal, Radius.keylineInset + 9)
        .padding(.vertical, Radius.keylineInset + 4)
        .background(sheeting.fill, in: shape)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.concentric(Radius.board, inset: Radius.keylineInset), style: .continuous)
                .strokeBorder(Color.signWhite, lineWidth: Radius.keylineWidth)
                .padding(Radius.keylineInset)
                .allowsHitTesting(false)
        }
        .modifier(HeadlightSweepEffect(trigger: sweepTrigger, shape: shape))
        .signTypeLimit()
        .scaleEffect(revealed || reduceMotion ? 1 : 0.985)
        .opacity(revealed ? 1 : 0)
        .animation(reduceMotion ? Motion.crossfade : Motion.boardSettle, value: revealed)
        .onAppear(perform: startIfNeeded)
        .onChange(of: items.count) { _, _ in startIfNeeded() }
    }

    private func rowAnimation(_ index: Int) -> Animation {
        guard playsIntro, !reduceMotion else { return Motion.crossfade }
        return Motion.rowSettle.delay(0.08 + Double(index) * Motion.rowStagger)
    }

    private func startIfNeeded() {
        guard !revealed, !items.isEmpty else { return }
        guard playsIntro else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { revealed = true }
            return
        }
        revealed = true
        if reduceMotion {
            onIntroFinished?()
        } else {
            sweepTrigger += 1
            Task {
                try? await Task.sleep(for: .seconds(Motion.sweepDelay + Motion.sweepDuration))
                onIntroFinished?()
            }
        }
    }
}

/// One destination on the board: service tile, what it is, the place name, a quiet line of
/// drive time and status, the distance right-aligned on the name's baseline, and a trailing
/// Go control. The row body opens the place; the Go control opens directions.
struct SignBoardRow<Detail: View>: View {
    let symbol: String
    /// What it is, for example "Shower".
    let label: String
    let name: String
    /// Nil when there is nothing to go to; the row then shows `name` as a quiet message.
    let meters: Double?
    var onOpen: (() -> Void)?
    var onGo: (() -> Void)?
    @ViewBuilder var detail: () -> Detail

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Tile width plus spacing, so the detail line starts under the name.
    @State private var textInset: CGFloat = 44 + Space.sm

    /// At the largest text sizes the distance moves up beside the label so the name gets the
    /// full column, instead of truncating beside a big numeral.
    private var isStacked: Bool { dynamicTypeSize >= .xxLarge }

    var body: some View {
        HStack(alignment: isStacked ? .top : .boardName, spacing: Space.xxs) {
            Button {
                onOpen?()
            } label: {
                Group {
                    if isStacked { stackedLayout } else { signLayout }
                }
                .padding(.vertical, 14)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .disabled(onOpen == nil)
            .accessibilityElement(children: .combine)
            .accessibilityHint(onOpen == nil ? "" : "Shows details")

            if let onGo, meters != nil {
                GoButton(placeName: name, style: .onSign, action: onGo)
                    .alignmentGuide(.boardName) { $0[VerticalAlignment.center] + 4 }
                    .padding(.top, isStacked ? 10 : 0)
            }
        }
    }

    /// Name and distance on one baseline, as on a real distance sign. The detail line sits
    /// under the name but runs the full width to the Go control, so drive time and its
    /// qualifier fit on one line far more often than they would beside the numeral.
    private var signLayout: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .boardName, spacing: Space.sm) {
                ServiceTile(symbol: symbol, size: .md)
                    .alignmentGuide(.boardName) { $0[VerticalAlignment.center] + 4 }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textInset = $0 + Space.sm }
                VStack(alignment: .leading, spacing: 3) {
                    labelText
                    nameText
                        .lineLimit(3)
                        .alignmentGuide(.boardName) { $0[.firstTextBaseline] }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let meters {
                    DistanceLegend(meters: meters)
                        .alignmentGuide(.boardName) { $0[.firstTextBaseline] }
                }
            }
            detail()
                .padding(.leading, textInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var stackedLayout: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            ServiceTile(symbol: symbol, size: .md)
            VStack(alignment: .leading, spacing: 3) {
                // Label and distance share a line while both fit whole; at the very largest
                // sizes the distance takes its own line rather than squeezing "Diesel".
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        labelText.fixedSize()
                        Spacer(minLength: Space.xs)
                        if let meters { DistanceLegend(meters: meters).fixedSize() }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        labelText
                        if let meters { DistanceLegend(meters: meters) }
                    }
                }
                nameText
                detail()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var labelText: some View {
        Text(label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.signGreenLegendSecondary)
    }

    private var nameText: some View {
        Text(name)
            .signFont(meters == nil ? .label : .legend)
            .foregroundStyle(meters == nil ? Color.signGreenLegendSecondary : Color.signWhite)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension SignBoardRow where Detail == EmptyView {
    init(symbol: String, label: String, name: String, meters: Double?, onOpen: (() -> Void)? = nil, onGo: (() -> Void)? = nil) {
        self.init(symbol: symbol, label: label, name: name, meters: meters, onOpen: onOpen, onGo: onGo) { EmptyView() }
    }
}

extension VerticalAlignment {
    /// Aligns a board row's distance and controls to the destination name.
    private enum BoardName: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    static let boardName = VerticalAlignment(BoardName.self)
}


// MARK: - Headlight sweep

/// A single specular highlight crossing the board, like high beams catching retroreflective
/// sheeting at night. Two soft bands of light (a broad bloom and a tight core) travel left to
/// right on a slight diagonal, added with `plusLighter` so they brighten the green and the
/// keyline rather than paint over them, while the sheeting lifts a touch as the light passes.
/// Nothing is left on screen afterwards. Runs once per `trigger` change.
private struct HeadlightSweepEffect<S: Shape>: ViewModifier {
    let trigger: Int
    let shape: S

    struct Values {
        var progress: CGFloat = 0
        var glow: Double = 0
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Values(), trigger: trigger) { view, values in
            view
                .brightness(values.glow)
                .overlay {
                    if values.progress > 0 && values.progress < 1 {
                        HeadlightBand(progress: values.progress)
                            .clipShape(shape)
                            .allowsHitTesting(false)
                    }
                }
        } keyframes: { _ in
            KeyframeTrack(\.progress) {
                LinearKeyframe(0, duration: Motion.sweepDelay)
                CubicKeyframe(0.5, duration: Motion.sweepDuration * 0.45)
                CubicKeyframe(1, duration: Motion.sweepDuration * 0.55)
            }
            KeyframeTrack(\.glow) {
                LinearKeyframe(0, duration: Motion.sweepDelay + Motion.sweepDuration * 0.2)
                CubicKeyframe(0.05, duration: Motion.sweepDuration * 0.3)
                CubicKeyframe(0, duration: Motion.sweepDuration * 0.5)
            }
        }
    }
}

private struct HeadlightBand: View {
    let progress: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let bloom = max(width * 0.5, 160)
            let travel = width + bloom * 2
            ZStack {
                Rectangle()
                    .fill(Color.white.opacity(0.09))
                    .frame(width: bloom, height: height * 2.2)
                    .blur(radius: 34)
                Rectangle()
                    .fill(Color.white.opacity(0.17))
                    .frame(width: bloom * 0.16, height: height * 2.2)
                    .blur(radius: 9)
            }
            .rotationEffect(.degrees(16))
            .position(x: -bloom + travel * progress, y: height / 2)
        }
        .blendMode(.plusLighter)
    }
}

#Preview("Sign board") {
    struct Item: Identifiable {
        let id: String
        let symbol: String
        let label: String
        let name: String
        let meters: Double?
    }
    let items = [
        Item(id: "a", symbol: "shower.fill", label: "Shower", name: "Snap Fitness Taupō", meters: 1_850),
        Item(id: "b", symbol: "tent.fill", label: "Sleep", name: "Reids Farm Recreation Reserve", meters: 4_200),
        Item(id: "c", symbol: "cart.fill", label: "Food", name: "PAK'nSAVE Taupō", meters: 2_100),
        Item(id: "d", symbol: "fuelpump.fill", label: "Diesel", name: "Nothing nearby", meters: nil),
    ]
    return ScrollView {
        SignBoard(items: items, playsIntro: true) { item in
            SignBoardRow(symbol: item.symbol, label: item.label, name: item.name, meters: item.meters, onOpen: {}, onGo: {}) {
                StatusPlate(status: .alwaysOpen, now: .now, context: .sign)
            }
        }
        .padding(20)
    }
    .background(Color.surface)
}

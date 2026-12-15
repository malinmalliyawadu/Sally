import SallyCore
import SwiftUI

/// A solid panel laid on art: one ink, no blur, no shadow. `keyInk` by default, `paper` where
/// the art behind is dark.
///
/// ```swift
/// Panel { Text("Tonight").lettering(.legend) }
/// Panel(.paper, padding: Space.md) { ... }
/// ```
struct Panel<Content: View>: View {
    enum Stock {
        case ink
        case paper

        var fill: Color {
            switch self {
            case .ink: .keyInk
            case .paper: .paper
            }
        }

        var text: Color {
            switch self {
            case .ink: .paper
            case .paper: .keyInk
            }
        }

        var secondaryText: Color {
            switch self {
            case .ink: .paperDim
            case .paper: .inkDim
            }
        }
    }

    var stock: Stock
    var padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(_ stock: Stock = .ink, padding: CGFloat = Space.md, @ViewBuilder content: @escaping () -> Content) {
        self.stock = stock
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .foregroundStyle(stock.text)
            .background(stock.fill, in: .rect(cornerRadius: Radius.panel, style: .continuous))
    }
}

/// A round control that floats on art: settings on a poster, the compass and locate buttons
/// on the map. Clear glass, like the system's own Search button beside the tab bar: the glyph
/// takes whichever ink reads over the art behind it. Sunlight glass when on; 46 pt.
///
/// ```swift
/// RoundButton("Settings", systemImage: "gearshape.fill") { ... }
/// ```
struct RoundButton: View {
    let title: String
    let systemImage: String
    var isOn = false
    /// Degrees to turn the glyph, for a compass.
    var rotation: Double = 0
    let action: () -> Void

    init(
        _ title: String, systemImage: String, isOn: Bool = false, rotation: Double = 0,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isOn = isOn
        self.rotation = rotation
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .bold))
                .rotationEffect(.degrees(rotation))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isOn ? AnyShapeStyle(Color.keyInk) : AnyShapeStyle(.primary))
                .frame(width: 46, height: 46)
                .glassFace(isOn ? .sunlight : nil, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.glassPress)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The four needs and how far each one is, under the art on Today: four tiles of clear
/// interactive glass, each its own button, so each swells under the finger on its own. Their
/// glyphs and figures take whichever ink reads over what is behind. Rounded tiles rather than
/// one capsule, so they never read as a second tab bar. One tap to each list.
///
/// ```swift
/// NeedsStrip(meters: { model.best(for: $0)?.distanceMeters }) { open($0) }
/// ```
struct NeedsStrip: View {
    let meters: (Essential) -> Double?
    let action: (Essential) -> Void

    private static let tile = RoundedRectangle(cornerRadius: 20, style: .continuous)

    var body: some View {
        GlassEffectContainer(spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                ForEach(Essential.allCases, id: \.self) { need in
                    Button { action(need) } label: { item(need) }
                        .buttonStyle(.glassPress)
                        .accessibilityLabel(label(need))
                        .accessibilityHint("Shows the list")
                }
            }
        }
        .artTypeLimit()
    }

    private func item(_ need: Essential) -> some View {
        VStack(spacing: Space.xxs) {
            Image(systemName: need.symbolName)
                .font(.system(size: 19, weight: .bold))
                .frame(height: 24)
            Group {
                if let parts = meters(need).map(Format.distanceParts) {
                    Text("\(parts.value) \(parts.unit)")
                        .contentTransition(.numericText())
                } else {
                    Text(need.title)
                }
            }
            .lettering(.label)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, Space.xxs)
        .frame(maxWidth: .infinity, minHeight: 64)
        .glassFace(in: Self.tile)
        .contentShape(Self.tile)
    }

    private func label(_ need: Essential) -> String {
        guard let meters = meters(need) else { return need.title }
        return "\(need.title), nearest \(DistanceLegend.spoken(meters))"
    }
}

/// One thing to look at on the map, as a chip in the `LensBar`.
struct LensItem: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
}

/// The row of lenses over the map: each decides what stands on the land. Each is a glass
/// capsule; the chosen one is sunlight glass and keeps itself in view; the rest are ink glass.
///
/// ```swift
/// LensBar(items: lenses, selection: $lens)
/// ```
struct LensBar: View {
    let items: [LensItem]
    @Binding var selection: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: Space.xs) {
                    HStack(spacing: Space.xs) {
                        ForEach(items) { item in
                            chip(item).id(item.id)
                        }
                    }
                }
                .padding(.horizontal, Space.screen)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection, initial: true) { _, chosen in
                withAnimation(Motion.adaptive(Motion.change, reduceMotion: reduceMotion)) {
                    scroller.scrollTo(chosen, anchor: .center)
                }
            }
        }
        .artTypeLimit()
    }

    private func chip(_ item: LensItem) -> some View {
        let isSelected = item.id == selection
        return Button {
            guard !isSelected else { return }
            Haptics.select()
            selection = item.id
        } label: {
            HStack(spacing: 7) {
                Image(systemName: item.symbol).font(.system(size: 15, weight: .bold))
                Text(item.title).lettering(.label)
            }
            .foregroundStyle(isSelected ? Color.keyInk : Color.paper)
            .padding(.horizontal, 15)
            .frame(minHeight: HitTarget.minimum)
            .glassFace(isSelected ? .sunlight : .keyInk, in: .capsule)
            .contentShape(.capsule)
            .animation(Motion.change, value: isSelected)
        }
        .buttonStyle(GlassPressStyle(haptic: false))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Sally: a white Mercedes Sprinter, long wheelbase, facing right. Drawn flat, so she sits on
/// any ink. Set the width; the height follows.
struct SprinterMark: View {
    var width: CGFloat = 90
    /// Turns her round to face left.
    var facesLeft = false

    var body: some View {
        Image(.sprinter)
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .scaleEffect(x: facesLeft ? -1 : 1)
            .accessibilityHidden(true)
    }
}

#Preview("On art") {
    @Previewable @State var lens = "sleep"
    VStack(spacing: 20) {
        LensBar(
            items: PlaceCategory.allCases.map { LensItem(id: $0.rawValue, title: $0.title, symbol: $0.pictogram) },
            selection: $lens
        )
        HStack {
            RoundButton("Settings", systemImage: "gearshape.fill") {}
            RoundButton("Locate", systemImage: "location.fill") {}
            RoundButton("Land", systemImage: "mountain.2.fill", isOn: true) {}
        }
        NeedsStrip(meters: { _ in 2_400 }) { _ in }.padding(.horizontal)
        Panel { Text("Tonight").lettering(.legend) }
        SprinterMark(width: 160)
    }
    .frame(maxHeight: .infinity)
    .background(Color(hex: 0x7FA98B))
}

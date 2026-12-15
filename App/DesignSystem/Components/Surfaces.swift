import SwiftUI

/// A flat card on the quiet surface: raised fill, one rule border, no shadow, no blur.
///
/// ```swift
/// Card { PlaceRow(...); CardDivider(); PlaceRow(...) }
/// Card(padding: Space.md) { Text("Anything") }
/// ```
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.panel, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.rule, lineWidth: 1))
    }
}

/// Rule between rows in a `Card`, inset to line up with the row text after the tile.
struct CardDivider: View {
    /// Leading inset. The default lines up with `PlaceRow` text.
    var inset: CGFloat = Space.md + PlaceTile.rowSide + Space.sm

    var body: some View {
        Rectangle()
            .fill(Color.rule)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

/// A section title in Gabarito with an optional trailing action, for example "See all".
///
/// ```swift
/// SectionHeader("More gyms", action: ("See all", { tab = .shower }))
/// ```
struct SectionHeader: View {
    let title: String
    var subtitle: String?
    /// A quiet figure on the right, for example how many rows follow.
    var count: Int?
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, subtitle: String? = nil, count: Int? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.count = count
        self.actionTitle = actionTitle
        self.action = action
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes the title takes the full width and the count and action
        // sit under it, rather than squeezing it into three lines beside "See all".
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    titles
                    if count != nil || actionTitle != nil {
                        HStack(alignment: .firstTextBaseline, spacing: Space.sm) { trailing }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    titles
                    Spacer(minLength: Space.sm)
                    trailing
                }
            }
        }
        .padding(.horizontal, Space.xxs)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .lettering(.heading)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if let count {
            Text(count.formatted())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .monospacedDigit()
                .accessibilityLabel("\(count) \(count == 1 ? "place" : "places")")
        }
        if let actionTitle, let action {
            Button(actionTitle, action: action)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .frame(minHeight: HitTarget.minimum)
                .contentShape(.rect)
                .buttonStyle(.pressable)
        }
    }
}

/// A selectable chip: icon plus words in a rule capsule, with an optional quiet count;
/// selected chips invert to ink. For filters ("Free", "Open now", "Want to go  1,102").
///
/// ```swift
/// Chip("Open now", systemImage: "clock", isSelected: openOnly) { openOnly.toggle() }
/// Chip(name, count: 1_102, isSelected: list == name) { list = name }
/// ```
struct Chip: View {
    let title: String
    var systemImage: String?
    var count: Int?
    var isSelected: Bool = false
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, count: Int? = nil, isSelected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button {
            Haptics.select()
            action()
        } label: {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).imageScale(.small)
                }
                Text(title)
                if let count {
                    Text(count.formatted())
                        .foregroundStyle(isSelected ? Color.ground.opacity(0.7) : Color.textSecondary)
                        .monospacedDigit()
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isSelected ? Color.ground : Color.textPrimary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(isSelected ? Color.textPrimary : Color.panel, in: .capsule)
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : Color.rule, lineWidth: 1))
            .frame(minHeight: HitTarget.minimum)
            .contentShape(.rect)
            .animation(Motion.change, value: isSelected)
        }
        .buttonStyle(PressableStyle(haptic: false))
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// An empty or blocked state that gives direction rather than apologising: a pictogram, a
/// short plain title, one line of guidance and an optional action.
///
/// ```swift
/// EmptyState(symbol: "location.slash.fill", title: "Location is off",
///            message: "Pick a town to plan around.", actionTitle: "Choose a town") { ... }
/// ```
struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .padding(.bottom, Space.xxs)
                .accessibilityHidden(true)
            Text(title)
                .lettering(.heading)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                InkButton(actionTitle, isWide: false, action: action)
                    .padding(.top, Space.xs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xl)
        .padding(.horizontal, Space.lg)
    }
}

/// A card that opens another screen: pictogram, title, quiet detail and a chevron.
/// Wrap it in a `NavigationLink` or `Button` with `.buttonStyle(.pressable)`.
///
/// ```swift
/// NavigationLink { DieselLogView() } label: { LinkCard(symbol: "fuelpump", title: "Diesel log", detail: "4 fill-ups") }
/// ```
struct LinkCard: View {
    let symbol: String
    let title: String
    var detail: String?

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .frame(minHeight: HitTarget.minimum)
        .background(Color.panel, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.rule, lineWidth: 1))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The pinned bottom area for a screen's primary action (Directions, Choose files, Import):
/// solid surface with a rule, so content scrolls cleanly beneath it.
///
/// ```swift
/// .safeAreaInset(edge: .bottom, spacing: 0) { BottomBar { GoButton(placeName: name) { ... } } }
/// ```
struct BottomBar<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: Space.xxs) {
            content()
        }
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.xs)
        .background(Color.ground)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.rule).frame(height: 1)
        }
    }
}

/// A screen title in Gabarito with where Sally is measuring from underneath ("Near Taupō",
/// "Around Tauranga"). Pass extra lines, such as how a list is ordered, in `accessory`.
struct ScreenTitle<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: () -> Accessory

    init(_ title: String, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.title = title
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(title)
                .lettering(.title)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            accessory()
            OriginLabel()
        }
        .artTypeLimit()
    }
}

extension ScreenTitle where Accessory == EmptyView {
    init(_ title: String) {
        self.init(title) { EmptyView() }
    }
}

/// Where distances are measured from, in the same words as the Now header: "Near Taupō"
/// following the van, "Around Tauranga" when planning ahead. Nothing before a first fix.
struct OriginLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let text {
            Label(text, systemImage: model.isPlanningAhead ? "mappin.and.ellipse" : "location.fill")
                .labelStyle(TightLabelStyle())
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var text: String? {
        if case .town(let chosen) = model.originSource { return "Around \(chosen.name)" }
        return model.nearestTownName.map { "Near \($0)" }
    }
}

/// Icon and title with a tighter gap than the system label, for inline facts. Also keeps a
/// label's icon inline inside a `List`, which otherwise sets it in a wide leading column.
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

#Preview("Surfaces") {
    ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader("More gyms", actionTitle: "See all") {}
            Card(padding: Space.md) {
                Text("Card content").foregroundStyle(Color.textPrimary)
            }
            HStack {
                Chip("Open now", systemImage: "clock", isSelected: true) {}
                Chip("Free", systemImage: "dollarsign") {}
            }
            Card {
                EmptyState(
                    symbol: "location.slash.fill", title: "Location is off",
                    message: "Pick a town to plan around.", actionTitle: "Choose a town"
                ) {}
            }
        }
        .padding()
    }
    .background(Color.ground)
}

/// A row of filter chips. It scrolls sideways at ordinary sizes; at accessibility sizes,
/// where only one chip and a sliver of the next would fit and the row reads as clipped,
/// the chips wrap onto lines instead so every choice is in view.
///
/// `inset` is the leading and trailing room inside the row, for rows that bleed to the
/// screen edges while their first chip lines up with the content.
struct ChipRow<Content: View>: View {
    var inset: CGFloat = 0
    var clipsToBounds = true
    @ViewBuilder var content: Content

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            FlowLayout(spacing: Space.xs) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, inset)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) { content }
                    .padding(.horizontal, inset)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(!clipsToBounds)
        }
    }
}

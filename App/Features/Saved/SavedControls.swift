import SallyCore
import SwiftUI

/// The top of Your places: search, how far to look, which list, and how many that leaves.
struct SavedControls: View {
    let listing: SavedListing
    @Binding var scope: SavedScope
    @Binding var list: String?
    @Binding var query: String
    var focus: FocusState<Bool>.Binding

    var body: some View {
        if listing.totalCount > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                SavedSearchField(text: $query, focus: focus)
                    .padding(.top, Space.sm)
                if query.isEmpty {
                    chipRow {
                        ForEach(SavedScope.allCases) { option in
                            Chip(option.title, isSelected: scope == option) { scope = option }
                        }
                    }
                }
                if listing.listNames.count > 1 {
                    chipRow {
                        Chip("All lists", systemImage: "list.bullet", isSelected: list == nil) { list = nil }
                        ForEach(listing.listNames, id: \.self) { name in
                            Chip(name, count: listing.listCounts[name], isSelected: list == name) {
                                list = list == name ? nil : name
                            }
                        }
                    }
                }
                countLine
                    .padding(.top, Space.xxs)
            }
        }
    }

    private func chipRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ChipRow(inset: Space.screen) { content() }
            .padding(.horizontal, -Space.screen)
    }

    private var countLine: some View {
        let shown = listing.hits.count
        return VStack(alignment: .leading, spacing: 3) {
            // One sentence, so at large sizes it wraps as prose with the numeral on the
            // first line's baseline rather than as a column beside the words.
            Text("\(Text(shown.formatted()).fontWeight(.bold).monospacedDigit()) \(countWords)")
                .font(.subheadline)
                .contentTransition(.numericText(value: Double(shown)))
                .foregroundStyle(Color.textPrimary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(shown) \(countWords)")
            RefinerStatusLine()
        }
        .padding(.horizontal, Space.xxs)
    }

    private var countWords: String {
        let one = listing.hits.count == 1
        let noun = one ? "place" : "places"
        if !listing.query.isEmpty { return one ? "match" : "matches" }
        let inList = list.map { " in \($0)" } ?? ""
        guard listing.hasOrigin else { return "\(noun)\(inList), A to Z" }
        switch scope {
        case .nearby: return "\(noun)\(inList) within 50 km"
        case .newZealand: return "\(noun)\(inList) in New Zealand"
        case .everywhere: return "\(noun)\(inList), nearest first"
        }
    }
}

/// Search within Your places: a quiet raised field with a clear button.
struct SavedSearchField: View {
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            TextField(typeSize.isAccessibilitySize ? "Search yours" : "Search names, notes and tags", text: $text)
                .accessibilityLabel("Search your places, notes and tags")
                .focused(focus)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .foregroundStyle(Color.textPrimary)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 32, height: HitTarget.minimum)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .transition(.opacity)
            }
        }
        .font(.body)
        .padding(.leading, Space.sm)
        .padding(.trailing, Space.xxs)
        .frame(minHeight: HitTarget.minimum)
        .background(Color.panel, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.rule, lineWidth: 1))
        .animation(Motion.change, value: text.isEmpty)
    }
}

/// A distance band's title over its rows ("5 to 20 km  48"), or a titled group with a line
/// of guidance under it.
struct SavedBandHeader: View {
    let title: String
    var count: Int?
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .lettering(.heading)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.sm)
                if let count {
                    Text(count.formatted())
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .monospacedDigit()
                        .accessibilityLabel("\(count) places")
                }
            }
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Space.xxs)
        .padding(.bottom, Space.xs)
    }
}

/// "212 saved places are further away. Show all of New Zealand".
struct SavedWidenButton: View {
    let count: Int
    let wider: SavedScope
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("\(count == 1 ? "1 of your places is" : "\(count.formatted()) of your places are") further away. Show \(wider.title.lowercasedFirst)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xs)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                .glassFace(in: .rect(cornerRadius: Radius.card, style: .continuous))
                .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.glassPress)
        .padding(.top, Space.sm)
    }
}

extension String {
    /// "All of New Zealand" to "all of New Zealand".
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

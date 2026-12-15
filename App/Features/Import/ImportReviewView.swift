import SallyCore
import SwiftUI

/// What an export holds, before anything is saved: the total as a hero figure that rolls as
/// lists are switched, where the places are, how many are new, each list with a switch, and
/// what was skipped, grouped in plain words.
struct ImportReviewView: View {
    let review: ImportReview
    @Bindable var session: GoogleImportSession
    let chooseAgain: () -> Void

    var body: some View {
        let counts = review.counts(enabledLists: session.enabledLists)
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                header(counts)
                figures(counts)
                listsCard
                if !review.notes.isEmpty { notesCard.id("notes") }
                Button(action: chooseAgain) {
                    Label("Choose other files", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                        .glassFace(in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.glassPress)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .onAppear {
            #if DEBUG
            if LaunchOptions.current.scrollTo == "notes" { proxy.scrollTo("notes", anchor: .bottom) }
            #endif
        }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar {
                InkButton(
                    counts.total == 0 ? "Choose a list to import" : "Import \(counts.total.formatted()) \(counts.total == 1 ? "place" : "places")",
                    systemImage: counts.total == 0 ? nil : "square.and.arrow.down",
                    isEnabled: counts.total > 0
                ) {
                    Haptics.commit()
                    session.commit()
                }
            }
        }
    }

    // MARK: Header

    private func header(_ counts: ImportReview.Counts) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(counts.total.formatted())
                    .lettering(.display)
                    .foregroundStyle(Color.textPrimary)
                    .contentTransition(.numericText(value: Double(counts.total)))
                    .animation(Motion.numeral, value: counts.total)
                Text(counts.total == 1 ? "place in your export" : "places in your export")
                    .lettering(.heading)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Text(newLine(counts))
                .font(.body)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.numericText())
                .animation(Motion.numeral, value: counts)
        }
    }

    private func newLine(_ counts: ImportReview.Counts) -> String {
        let lists = review.lists.count
        let listWords = "from \(lists) \(lists == 1 ? "list" : "lists")"
        if counts.total == 0 { return "Switch on at least one list below." }
        if counts.updates == 0 { return "All new to Sally, \(listWords)." }
        if counts.new == 0 { return "All already in Sally, \(listWords). Importing updates them; nothing doubles up." }
        return "\(counts.new.formatted()) new, \(counts.updates.formatted()) already in Sally and updated, \(listWords)."
    }

    /// New Zealand, elsewhere and unplaced as three figures on one card.
    private func figures(_ counts: ImportReview.Counts) -> some View {
        Card {
            HStack(spacing: 0) {
                figure(counts.newZealand, "In New Zealand")
                Rectangle().fill(Color.rule).frame(width: 1).padding(.vertical, Space.sm)
                figure(counts.elsewhere, "Overseas")
                if counts.unplaced > 0 {
                    Rectangle().fill(Color.rule).frame(width: 1).padding(.vertical, Space.sm)
                    figure(counts.unplaced, "Not placed")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func figure(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted())
                .lettering(.figure)
                .foregroundStyle(Color.textPrimary)
                .contentTransition(.numericText(value: Double(value)))
                .animation(Motion.numeral, value: value)
            Text(label)
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .combine)
    }

    // MARK: Lists

    private var listsCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader("Lists", subtitle: "Everything is on. Switch off what you do not want in Sally.")
            Card {
                ForEach(Array(review.lists.enumerated()), id: \.element.id) { index, list in
                    if index > 0 { CardDivider() }
                    ListToggleRow(list: list, isOn: binding(for: list.id))
                }
            }
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { session.enabledLists.contains(id) },
            set: { on in
                if on { session.enabledLists.insert(id) } else { session.enabledLists.remove(id) }
            }
        )
    }

    // MARK: Notes

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader("Worth knowing")
            Card {
                ForEach(Array(review.notes.enumerated()), id: \.element.id) { index, note in
                    if index > 0 { CardDivider(inset: Space.md + 24 + Space.sm) }
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        Image(systemName: note.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        Text(note.text)
                            .font(.subheadline)
                            .foregroundStyle(note.isQuiet ? Color.textSecondary : Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                }
            }
        }
    }
}

/// A list in the review: its Google pictogram tile, name and count, and a switch.
private struct ListToggleRow: View {
    let list: ImportReview.List
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn.animation(Motion.change)) {
            HStack(spacing: Space.sm) {
                ServiceTile(symbol: SavedItem.symbol(forLists: [list.name]), size: .sm)
                VStack(alignment: .leading, spacing: 2) {
                    Text(list.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(list.count.formatted()) \(list.count == 1 ? "place" : "places")")
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
        .tint(Color.bush)
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .frame(minHeight: HitTarget.minimum)
        .onChange(of: isOn) { _, _ in Haptics.select() }
    }
}

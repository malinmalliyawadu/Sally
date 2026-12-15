import SallyCore
import SwiftUI

/// Managing what came in from Google Maps: each imported list with its count and a way to
/// remove it, the background pinpointing, and removing everything. Every removal is
/// confirmed first and can be undone for a few seconds after.
struct ImportedPlacesView: View {
    @Environment(UserStore.self) private var store
    private var refiner: PinRefiner { .shared }
    @State private var confirming: Removal?
    @State private var undo: (message: String, removal: PinRemoval)?
    @State private var undoTask: Task<Void, Never>?
    @State private var working = false

    private enum Removal: Identifiable {
        case list(String, count: Int)
        case all(count: Int)

        var id: String {
            switch self {
            case .list(let name, _): "list:\(name)"
            case .all: "all"
            }
        }
    }

    var body: some View {
        let lists = store.importedListCounts()
        let total = store.importedPinCount()
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                if total == 0 {
                    Card {
                        EmptyState(
                            symbol: "bookmark",
                            title: "Nothing imported",
                            message: "Places you bring in from Google Maps appear here, list by list."
                        )
                    }
                } else {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            Text(total.formatted())
                                .signFont(.display)
                                .foregroundStyle(Color.ink)
                                .contentTransition(.numericText(value: Double(total)))
                            Text(total == 1 ? "place from Google Maps" : "places from Google Maps")
                                .signFont(.heading)
                                .foregroundStyle(Color.inkSecondary)
                        }
                        .animation(Motion.numeral, value: total)
                        RefinerStatusLine()
                    }

                    VStack(alignment: .leading, spacing: Space.xs) {
                        SectionHeader("Lists", subtitle: "A place in two lists stays when you remove one of them.")
                        Card {
                            ForEach(Array(lists.enumerated()), id: \.element.name) { index, list in
                                if index > 0 { CardDivider() }
                                listRow(list.name, count: list.count)
                            }
                        }
                    }

                    if refiner.status.unmatched > 0 {
                        NavigationLink {
                            PlacesToCheckView()
                        } label: {
                            LinkCard(
                                symbol: "scope",
                                title: "Places to check",
                                detail: "\(refiner.status.unmatched.formatted()) Sally could not pinpoint"
                            )
                        }
                        .buttonStyle(.pressable)
                    }

                    SecondaryButton("Remove all imported places", systemImage: "trash") {
                        confirming = .all(count: total)
                    }
                    .disabled(working)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl * 2)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .background(Color.surface)
        .navigationTitle("Imported places")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            titleVisibility: .visible, presenting: confirming
        ) { removal in
            Button(confirmButton(removal), role: .destructive) { remove(removal) }
            Button("Cancel", role: .cancel) {}
        } message: { removal in
            switch removal {
            case .list: Text("Places that are also in another list stay, in that list. You can undo this straight after.")
            case .all: Text("Your saved dataset places stay. You can undo this straight after, or import again any time.")
            }
        }
        .overlay(alignment: .bottom) {
            UndoBar(message: undo?.message) { restore() }
        }
    }

    private func listRow(_ name: String, count: Int) -> some View {
        HStack(spacing: Space.sm) {
            ServiceTile(symbol: SavedItem.symbol(forLists: [name]), size: .sm)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.ink)
                Text("\(count.formatted()) \(count == 1 ? "place" : "places")")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkSecondary)
                    .contentTransition(.numericText(value: Double(count)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                confirming = .list(name, count: count)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.title3)
                    .foregroundStyle(Color.inkSecondary)
                    .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .disabled(working)
            .accessibilityLabel("Remove \(name)")
        }
        .padding(.leading, Space.md)
        .padding(.trailing, Space.xxs)
        .padding(.vertical, Space.xxs)
        .frame(minHeight: HitTarget.minimum + Space.xs)
    }

    private var confirmTitle: String {
        switch confirming {
        case .list(let name, let count): "Remove the \(count.formatted()) \(count == 1 ? "place" : "places") in \(name)?"
        case .all(let count): "Remove all \(count.formatted()) imported places?"
        case nil: ""
        }
    }

    private func confirmButton(_ removal: Removal) -> String {
        switch removal {
        case .list(let name, _): "Remove \(name)"
        case .all(let count): "Remove \(count.formatted()) places"
        }
    }

    private func remove(_ removal: Removal) {
        working = true
        Task {
            let result: PinRemoval
            let message: String
            switch removal {
            case .list(let name, let count):
                result = await store.removeImportedList(name)
                message = "Removed \(count.formatted()) from \(name)"
            case .all(let count):
                result = await store.removeAllImported()
                message = "Removed \(count.formatted()) imported places"
            }
            working = false
            Haptics.commit()
            offerUndo(message, result)
        }
    }

    private func offerUndo(_ message: String, _ removal: PinRemoval) {
        undo = (message, removal)
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            undo = nil
        }
    }

    private func restore() {
        guard let removal = undo?.removal else { return }
        undo = nil
        undoTask?.cancel()
        Task { await store.restore(removal) }
    }
}

/// The refiner's quiet status: "Pinpointing 212 of 348 places" while a pass runs, or how
/// far it got once some pins are pinpointed. Nothing before the first pin is pinpointed
/// and no pass is running, so a fresh import never reads "0 of 1,155".
struct RefinerStatusLine: View {
    private var refiner: PinRefiner { .shared }
    @Environment(Connectivity.self) private var connectivity

    var body: some View {
        if let text {
            Label {
                Text(text)
                    .contentTransition(.numericText())
                    .animation(Motion.numeral, value: text)
            } icon: {
                Image(systemName: refiner.status.pending > 0 ? "scope" : "checkmark.circle")
            }
            .font(.footnote)
            .foregroundStyle(Color.inkSecondary)
        }
    }

    private var text: String? {
        let status = refiner.status
        guard status.total > 0 else { return nil }
        if status.pending == 0 {
            return status.unmatched > 0
                ? "\(status.done.formatted()) of \(status.total.formatted()) pinpointed or checked, \(status.unmatched.formatted()) to look at"
                : "All \(status.total.formatted()) places pinpointed"
        }
        if refiner.isActive {
            return "Pinpointing \(status.done.formatted()) of \(status.total.formatted()) places"
        }
        guard status.done > 0 else { return nil }
        if !connectivity.isOnline {
            return "\(status.done.formatted()) of \(status.total.formatted()) pinpointed. The rest wait for signal."
        }
        return "\(status.done.formatted()) of \(status.total.formatted()) places pinpointed so far"
    }
}

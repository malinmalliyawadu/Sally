import Foundation
import SallyCore
import SwiftData

/// The heavy writes to Malin's own pins, on a context of their own and off the main actor:
/// importing a thousand pins, removing a list, putting them back. Each call saves once.
///
/// After a call returns, tell the main store with `UserStore.storeChangedElsewhere()` (the
/// `UserStore` wrappers below do this), so views refetch.
@ModelActor
actor PinWriter {
    /// Inserts and updates pins under `PinMerge` rules. `progress` gets 0...1 as records are
    /// matched; the save that follows is reported as `saving`.
    func upsert(
        _ records: [PinRecord], now: Date, progress: @escaping @Sendable (PinWriteProgress) -> Void
    ) -> (inserted: Int, updated: Int) {
        progress(.matching(0))
        let existing = (try? modelContext.fetch(FetchDescriptor<SavedPin>())) ?? []
        var index = PinMerge.Index(existing)
        let result = PinMerge.apply(records, to: &index, in: modelContext, now: now) { fraction in
            progress(.matching(fraction))
        }
        progress(.saving)
        try? modelContext.save()
        return result
    }

    /// Takes `list` off every imported pin. Pins left in no list are deleted. Returns what
    /// is needed to undo it.
    func removeList(_ list: String) -> PinRemoval {
        let pins = importedPins().filter { $0.listNames.contains(list) }
        var removal = PinRemoval(scope: .list(list))
        for pin in pins {
            if pin.listNames.count <= 1 {
                removal.deleted.append(PinSnapshot(pin))
                modelContext.delete(pin)
            } else {
                removal.unlisted.append(pin.key)
                pin.listNames.removeAll { $0 == list }
            }
        }
        try? modelContext.save()
        return removal
    }

    /// Deletes every pin that came from a Google Takeout import.
    func removeAllImported() -> PinRemoval {
        var removal = PinRemoval(scope: .allImported)
        for pin in importedPins() {
            removal.deleted.append(PinSnapshot(pin))
            modelContext.delete(pin)
        }
        try? modelContext.save()
        return removal
    }

    /// Puts back what `removeList(_:)` or `removeAllImported()` took away.
    func restore(_ removal: PinRemoval) {
        let existing = (try? modelContext.fetch(FetchDescriptor<SavedPin>())) ?? []
        let byKey = Dictionary(existing.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for snapshot in removal.deleted where byKey[snapshot.key] == nil {
            modelContext.insert(snapshot.makePin())
        }
        if case .list(let list) = removal.scope {
            for key in removal.unlisted {
                guard let pin = byKey[key], !pin.listNames.contains(list) else { continue }
                pin.listNames.append(list)
            }
        }
        try? modelContext.save()
    }

    /// Deletes every own pin. DEBUG launch argument `-sallyClearPins` only.
    func removeEverything() {
        try? modelContext.delete(model: SavedPin.self)
        try? modelContext.save()
    }

    private func importedPins() -> [SavedPin] {
        let all = (try? modelContext.fetch(FetchDescriptor<SavedPin>())) ?? []
        return all.filter(\.isImported)
    }
}

/// Where a background import is.
nonisolated enum PinWriteProgress: Sendable, Equatable {
    /// Matching records against stored pins, 0...1.
    case matching(Double)
    /// Writing the result to disk.
    case saving
}

/// What a removal took away, so it can be put back.
nonisolated struct PinRemoval: Sendable, Equatable {
    enum Scope: Sendable, Equatable {
        case list(String)
        case allImported
    }

    var scope: Scope
    /// Pins deleted outright.
    var deleted: [PinSnapshot] = []
    /// Keys of pins that stayed (they are in other lists) and only lost the list.
    var unlisted: [String] = []

    /// How many places left the list or the collection.
    var count: Int { deleted.count + unlisted.count }
}

extension UserStore {
    private static let writer = PinWriter(modelContainer: UserStore.shared.container)

    /// Imports a batch of pins off the main actor in one save, then refreshes. Re-imports
    /// update rather than duplicate (see `PinMerge`).
    func importPins(
        _ records: [PinRecord], progress: @escaping @Sendable (PinWriteProgress) -> Void = { _ in }
    ) async -> (inserted: Int, updated: Int) {
        let writer = writer(for: self)
        let result = await writer.upsert(records, now: AppClock.now, progress: progress)
        storeChangedElsewhere()
        return result
    }

    /// Removes one imported list. Places also in another list stay, in that list.
    func removeImportedList(_ list: String) async -> PinRemoval {
        let removal = await writer(for: self).removeList(list)
        storeChangedElsewhere()
        return removal
    }

    func removeAllImported() async -> PinRemoval {
        let removal = await writer(for: self).removeAllImported()
        storeChangedElsewhere()
        return removal
    }

    func restore(_ removal: PinRemoval) async {
        await writer(for: self).restore(removal)
        storeChangedElsewhere()
    }

    func removeAllPins() async {
        await writer(for: self).removeEverything()
        storeChangedElsewhere()
    }

    /// The shared writer for the app's store; a fresh one for any other (in-memory) store.
    private func writer(for store: UserStore) -> PinWriter {
        store === UserStore.shared ? Self.writer : PinWriter(modelContainer: store.container)
    }
}

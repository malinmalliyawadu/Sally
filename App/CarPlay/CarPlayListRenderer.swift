import CarPlay

/// Keeps one `CPListTemplate` showing a `CarPlayList`, changing as little as possible.
///
/// When the new content has the same shape (sections, headers, row counts) the existing
/// rows are updated in place with `CPListItem`'s setters, and only the fields that changed
/// are touched: the list keeps its scroll position and nothing flickers. Only a change of
/// shape (a saved place coming into range, the header switching town) reloads the sections.
@MainActor
final class CarPlayListRenderer {
    let template: CPListTemplate
    private let artwork: CarPlayArtworkRenderer
    private let perform: (CarPlayAction) -> Void
    private var content: CarPlayList?
    private var rows: [[CPListItem]] = []

    /// - Parameter perform: runs a row's action when it is chosen.
    init(title: String, artwork: CarPlayArtworkRenderer, perform: @escaping (CarPlayAction) -> Void) {
        template = CPListTemplate(title: title, sections: [])
        self.artwork = artwork
        self.perform = perform
    }

    func show(_ next: CarPlayList) {
        defer { content = next }
        applyEmptyView(next)
        if let content, content.hasSameShape(as: next) {
            for (s, section) in next.sections.enumerated() {
                for (i, item) in section.items.enumerated() {
                    update(rows[s][i], from: content.sections[s].items[i], to: item)
                }
            }
            return
        }
        rows = next.sections.map { $0.items.map(makeRow) }
        template.updateSections(zip(next.sections, rows).map { section, items in
            CPListSection(items: items, header: section.header, sectionIndexTitle: nil)
        })
    }

    /// Sets again every row's image that is a photo, after `CarPlayArtworkRenderer` has
    /// decoded one; spots never change and are left alone.
    func refreshPhotos() {
        guard let content else { return }
        for (s, section) in content.sections.enumerated() {
            for (i, item) in section.items.enumerated() {
                guard case .photo = item.artwork else { continue }
                rows[s][i].setImage(item.artwork.flatMap(artwork.image(for:)))
            }
        }
    }

    // MARK: Rows

    private func makeRow(_ item: CarPlayItem) -> CPListItem {
        let row = CPListItem(text: item.text, detailText: item.detail, image: item.artwork.flatMap(artwork.image(for:)))
        row.accessoryType = item.showsDisclosure ? .disclosureIndicator : .none
        row.isEnabled = item.isEnabled
        row.handler = handler(for: item.action)
        if let progress = item.progress { row.playbackProgress = progress }
        return row
    }

    private func update(_ row: CPListItem, from old: CarPlayItem, to new: CarPlayItem) {
        if old.text != new.text { row.setText(new.text) }
        if old.detail != new.detail { row.setDetailText(new.detail) }
        if old.artwork != new.artwork { row.setImage(new.artwork.flatMap(artwork.image(for:))) }
        if old.showsDisclosure != new.showsDisclosure { row.accessoryType = new.showsDisclosure ? .disclosureIndicator : .none }
        if old.isEnabled != new.isEnabled { row.isEnabled = new.isEnabled }
        if old.action != new.action { row.handler = handler(for: new.action) }
        if old.progress != new.progress { row.playbackProgress = new.progress ?? 0 }
    }

    private func handler(for action: CarPlayAction) -> ((any CPSelectableListItem, @escaping () -> Void) -> Void)? {
        guard action != .none else { return nil }
        return { [perform] _, completion in
            perform(action)
            completion()
        }
    }

    private func applyEmptyView(_ list: CarPlayList) {
        let titles = list.emptyTitle.map { [$0] } ?? []
        let subtitles = list.emptySubtitle.map { [$0] } ?? []
        if template.emptyViewTitleVariants != titles { template.emptyViewTitleVariants = titles }
        if template.emptyViewSubtitleVariants != subtitles { template.emptyViewSubtitleVariants = subtitles }
        if template.showsSpinnerWhileEmpty != list.showsSpinnerWhileEmpty { template.showsSpinnerWhileEmpty = list.showsSpinnerWhileEmpty }
    }
}

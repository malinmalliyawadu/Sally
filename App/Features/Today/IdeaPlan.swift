import SallyCore
import SwiftUI

/// The plan under a poster, on one panel of clear glass: what to do there, then where to sleep
/// after. Each row opens its place. Like the needs strip and the tab bar under it, its words
/// take whichever ink reads over the art behind.
struct IdeaPlan: View {
    let idea: DayIdea
    let open: (DayIdea.Step) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(height: 1)
                        .padding(.leading, Self.textInset)
                }
                PlanRow(row: row) { open(row.step) }
            }
        }
        .padding(.vertical, Space.xxs)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.panel, style: .continuous))
    }

    /// Where row text starts, past the pictogram.
    static let textInset: CGFloat = Space.md + 28 + Space.sm

    struct Row {
        let step: DayIdea.Step
        let symbol: String
        let title: String
        let detail: String?
        let photo: PhotoSubject?
    }

    /// The steps the plan shows, in order: the thing itself, then the night after. When the
    /// idea is itself a camp: the camp, then something close to it. Pure, so the poster can
    /// be composed for the plan's height before anything is drawn.
    static func steps(for idea: DayIdea) -> [DayIdea.Step] {
        var steps: [DayIdea.Step] = []
        let hero = idea.steps.first { $0.role == .main } ?? idea.steps.first { $0.distanceFromHeroMeters == 0 }
        if let hero { steps.append(hero) }
        if let sleep = idea.sleepStep, sleep != hero {
            steps.append(sleep)
        } else if let nearby = idea.steps.first(where: { $0.role == .nearby }),
                  hero?.role == .sleep || idea.leadLine != idea.nearbyLine {
            // A row for the stop close by, unless the first row already leads with it.
            steps.append(nearby)
        }
        return steps
    }

    private static func photo(for placeID: String) -> PhotoSubject? {
        guard let place = AppModel.shared.place(id: placeID), let photo = PhotoCatalog.shared.photo(for: placeID) else { return nil }
        return PhotoSubject(place: place, bundled: photo)
    }

    private var rows: [Row] {
        Self.steps(for: idea).enumerated().map { index, step in
            if index == 0 {
                let isCamp = step.role == .sleep
                return Row(
                    step: step,
                    symbol: isCamp ? "moon.stars.fill" : symbol(step),
                    title: isCamp ? campTitle : idea.leadLine,
                    detail: isCamp ? campDetail(step) : idea.leadDetail,
                    photo: step.placeID.flatMap(Self.photo(for:))
                )
            }
            if step.role == .sleep {
                return Row(step: step, symbol: "moon.stars.fill", title: "Sleep at \(step.name)", detail: stepDetail(step), photo: nil)
            }
            return Row(step: step, symbol: symbol(step), title: step.name, detail: stepDetail(step), photo: nil)
        }
    }

    /// "Holiday park, paid" where the camp's own line is a bare fact ("Paid"); the line as it
    /// is when it already says more ("Free, toilets, sunset 8:36 pm").
    private var campTitle: String {
        let tagline = idea.tagline
        guard tagline.count < 16, let first = tagline.first else { return tagline }
        return "\(idea.kindLabel), \(first.lowercased())\(tagline.dropFirst())"
    }

    /// Tonight's camp by its full name when the poster shortens it, then the advisory:
    /// "Hipapatua/Reid's Farm Campsite. Check the signs on site".
    private func campDetail(_ step: DayIdea.Step) -> String? {
        var parts: [String] = []
        if let list = idea.listNote { parts.append(list) }
        if step.name != idea.posterTitle { parts.append(step.name) }
        if step.bookingRequired { parts.append("Book ahead") }
        if let advisory = step.advisory { parts.append(advisory) }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// "Free, 900 m on. Check the signs on site"
    private func stepDetail(_ step: DayIdea.Step) -> String? {
        var parts: [String] = []
        if let detail = step.detail, !detail.isEmpty { parts.append(detail) }
        if step.distanceFromHeroMeters >= 100 { parts.append("\(Format.distance(step.distanceFromHeroMeters)) on") }
        var text = parts.joined(separator: ", ")
        if step.bookingRequired { text += text.isEmpty ? "Book ahead" : ". Book ahead" }
        if let advisory = step.advisory { text += text.isEmpty ? advisory : ". \(advisory)" }
        return text.isEmpty ? nil : text
    }

    private func symbol(_ step: DayIdea.Step) -> String {
        if let id = step.placeID, let place = model.place(id: id) { return place.symbolName }
        return step.kind?.symbolName ?? "bookmark.fill"
    }
}

/// One line of the plan: pictogram, what it is and a quieter line, the photo if there is one.
private struct PlanRow: View {
    let row: IdeaPlan.Row
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.sm) {
                Image(systemName: row.symbol)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if let detail = row.detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let photo = row.photo, let credit = PlacePictures.shared.credit(for: photo) {
                        Text(credit)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                if let photo = row.photo {
                    PhotoImage(subject: photo)
                        .frame(width: 58, height: 58)
                        .clipShape(.rect(cornerRadius: Radius.thumb, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the place")
    }
}

import SallyCore
import SwiftUI

/// A titled block on the detail screen: a Gabarito heading over its content.
struct DetailSection<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title, subtitle: subtitle)
            content()
        }
    }
}

/// One fact: a quiet pictogram, a small caption and the value. Values can be selected.
struct FactRow: View {
    let symbol: String
    let title: String
    let value: String
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                Text(value)
                    .font(.body)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .combine)
    }
}

/// A list of facts in one card, hairlines between them.
struct FactList: View {
    let facts: [Fact]
    /// Matches `FactRow`'s scaled icon column so hairlines line up with the text.
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

    struct Fact: Hashable {
        let symbol: String
        let title: String
        let value: String
    }

    var body: some View {
        Card {
            ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                if index > 0 { CardDivider(inset: Space.md + iconWidth + Space.sm) }
                FactRow(symbol: fact.symbol, title: fact.title, value: fact.value)
            }
        }
    }
}

// MARK: - Hours

/// A week of hours, Monday first, with today marked by a bar and bold type. Handles open all
/// week, hours that change by date (shows this week and says so), and hours Sally cannot
/// read (shows the source's own text).
struct HoursCard: View {
    let raw: String
    let now: Date

    var body: some View {
        let hours = OpeningHours(raw)
        Card {
            if hours.isAlwaysOpen {
                everyDay
            } else if let week = hours.week(containing: now) {
                let today = (Calendar.newZealand.component(.weekday, from: now) + 5) % 7 + 1 // ISO: Monday is 1
                ForEach(week, id: \.weekday) { day in
                    DayRow(day: day, isToday: day.weekday == today)
                }
                .padding(.vertical, 2)
                if hours.variesByDate {
                    note("Hours change through the year. This is this week.")
                }
            } else {
                Text(raw)
                    .font(.body)
                    .foregroundStyle(Color.textPrimary)
                    .textSelection(.enabled)
                    .padding(Space.md)
                note("Sally could not read these hours, so this is the source's own wording.")
            }
        }
    }

    private var everyDay: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "clock.fill")
                .foregroundStyle(Color.textPrimary)
                .accessibilityHidden(true)
            Text("Open 24 hours, every day")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
        }
        .padding(Space.md)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.textSecondary)
            .padding(.horizontal, Space.md)
            .padding(.bottom, Space.sm)
            .padding(.top, Space.xxs)
            .fixedSize(horizontal: false, vertical: true)
    }

    private struct DayRow: View {
        let day: DayHours
        let isToday: Bool

        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        var body: some View {
            let layout = dynamicTypeSize >= .accessibility1
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.sm))
            layout {
                Text(isToday ? "Today" : Format.weekdayName(day.weekday))
                    .font(isToday ? .body.weight(.bold) : .body)
                    .foregroundStyle(Color.textPrimary)
                if dynamicTypeSize < .accessibility1 { Spacer(minLength: Space.sm) }
                Text(Format.dayHours(day))
                    .font(isToday ? .body.weight(.bold).monospacedDigit() : .body.monospacedDigit())
                    .foregroundStyle(isToday ? Color.textPrimary : (day.isClosed || day.isUnknown ? Color.textSecondary : Color.textPrimary))
                    .multilineTextAlignment(dynamicTypeSize >= .accessibility1 ? .leading : .trailing)
            }
            .padding(.leading, Space.md + 4)
            .padding(.trailing, Space.md)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                if isToday {
                    Capsule()
                        .fill(Color.textPrimary)
                        .frame(width: 4)
                        .padding(.vertical, 6)
                        .padding(.leading, 6)
                }
            }
            .background(isToday ? Color.panelPressed : Color.clear)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(isToday ? "Today, " : "")\(Format.weekdayName(day.weekday)), \(Format.dayHours(day))")
        }
    }
}

// MARK: - Facilities

/// Facilities as service pictograms in a tidy two-column grid, one column at the largest
/// text sizes.
struct FacilitiesGrid: View {
    let facilities: [Facility]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Space.sm, alignment: .leading),
            count: dynamicTypeSize >= .accessibility1 ? 1 : 2
        )
        Card(padding: Space.md) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: Space.sm) {
                ForEach(facilities, id: \.self) { facility in
                    HStack(spacing: Space.sm) {
                        ServiceTile(symbol: facility.symbolName, size: .sm)
                        Text(facility.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Note

/// Malin's own note on a saved place or pin. Saves as he types (lightly debounced) and again
/// when the screen goes away, so nothing typed is lost.
struct NoteCard: View {
    let initial: String?
    let save: (String?) -> Void

    @State private var draft = ""
    @State private var loaded = false
    @FocusState private var focused: Bool

    var body: some View {
        Card(padding: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label("Your note", systemImage: "square.and.pencil")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                TextField("Add a note, like where to park", text: $draft, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1...8)
                    .focused($focused)
                    .submitLabel(.done)
                    .frame(minHeight: 28)
            }
        }
        .contentShape(.rect)
        .onTapGesture { focused = true }
        .onAppear {
            guard !loaded else { return }
            draft = initial ?? ""
            loaded = true
        }
        .task(id: draft) {
            guard loaded, draft != (initial ?? "") else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            save(draft)
        }
        .onDisappear {
            if loaded, draft != (initial ?? "") { save(draft) }
        }
        .toolbar {
            if focused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focused = false }.fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Figures

/// Real numbers, set big in Gabarito with a quiet caption under each: a walk's time and
/// length, a camp's nights and sites. Two columns, one at the largest text sizes. Words
/// never go here: they are `FactList` rows.
struct FigureGrid: View {
    struct Cell: Hashable {
        let symbol: String
        let title: String
        let value: String
    }

    let cells: [Cell]
    var footnote: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Space.md, alignment: .topLeading),
            count: dynamicTypeSize >= .accessibility1 ? 1 : 2
        )
        Card(padding: Space.md) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: Space.lg) {
                ForEach(cells, id: \.title) { cell in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(cell.value)
                            .lettering(.distance)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                        Label(cell.title, systemImage: cell.symbol)
                            .labelStyle(TightLabelStyle())
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Phrase.list([cell.title, cell.value]))
                }
            }
            if let footnote {
                Text(footnote)
                    .font(.subheadline)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.top, Space.md)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Figures over rows: the numbers large, then the plain facts, label first.
struct FactsBlock: View {
    let facts: DetailFacts
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if !facts.figures.isEmpty {
                FigureGrid(cells: facts.figures, footnote: facts.rows.isEmpty ? footnote : nil)
            }
            if !facts.rows.isEmpty {
                FactList(facts: facts.rows)
            }
            if !facts.rows.isEmpty || facts.figures.isEmpty, let footnote {
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, Space.xxs)
            }
        }
    }
}

// MARK: - Distance

/// How far, with the drive beside it, under a detail's name: "12.4 km  about 14 min drive".
/// An approximate position says "about" before the figure. Set in the inks of whatever it
/// sits on: the poster's sky or the title panel.
struct DetailDistance: View {
    let meters: Double
    var isApproximate = false
    var drive: String?
    var driveSymbol = "car.fill"
    var ink: Color = .textPrimary
    var secondaryInk: Color = .textSecondary

    /// The same distance in other inks.
    func inks(_ ink: Color, _ secondaryInk: Color) -> DetailDistance {
        var copy = self
        copy.ink = ink
        copy.secondaryInk = secondaryInk
        return copy
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // One text, so the figure, its unit and the drive wrap and lay out as a line of type.
        let parts = Format.distanceParts(meters)
        let unitFont = Lettering.distanceUnit.font(for: dynamicTypeSize)
        var line = Text("")
        if isApproximate {
            line = Text("\(Text("about").font(unitFont).foregroundStyle(secondaryInk)) ")
        }
        line = Text("\(line)\(Text(parts.value).font(Lettering.distance.font(for: dynamicTypeSize)).tracking(Lettering.distance.tracking).foregroundStyle(ink))\u{2009}\(Text(parts.unit).font(unitFont).foregroundStyle(secondaryInk))")
        if let drive {
            let driveText = Text("\(Image(systemName: driveSymbol)) \(drive) drive")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(secondaryInk)
            line = Text("\(line)   \(driveText)")
        }
        return line
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Phrase.list([
                (isApproximate ? "About " : "") + DistanceLegend.spoken(meters) + " away", drive.map { "\($0) drive" },
            ]))
    }
}

// MARK: - Nearby

/// What is around a place that fits it, with distances measured from the place itself.
/// Rows push the same detail.
struct NearbySection: View {
    let title: String
    var subtitle: String?
    let hits: [PlaceHit]
    let now: Date
    let open: (Place) -> Void

    var body: some View {
        if !hits.isEmpty {
            DetailSection(title: title, subtitle: subtitle) {
                Card {
                    ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                        if index > 0 { CardDivider() }
                        PlaceRow(hit: hit, now: now) { open(hit.place) }
                    }
                }
            }
        }
    }
}

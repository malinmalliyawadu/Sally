import SallyCore
import SwiftUI

/// A titled block on the detail screen: a sign-type heading over its content.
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
                .foregroundStyle(Color.inkSecondary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                Text(value)
                    .font(.body)
                    .foregroundStyle(Color.ink)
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
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .padding(Space.md)
                note("Sally could not read these hours, so this is the source's own wording.")
            }
        }
    }

    private var everyDay: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "clock.fill")
                .foregroundStyle(Color.ink)
                .accessibilityHidden(true)
            Text("Open 24 hours, every day")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.ink)
        }
        .padding(Space.md)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.inkSecondary)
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
                    .foregroundStyle(Color.ink)
                if dynamicTypeSize < .accessibility1 { Spacer(minLength: Space.sm) }
                Text(Format.dayHours(day))
                    .font(isToday ? .body.weight(.bold).monospacedDigit() : .body.monospacedDigit())
                    .foregroundStyle(isToday ? Color.ink : (day.isClosed || day.isUnknown ? Color.inkSecondary : Color.ink))
                    .multilineTextAlignment(dynamicTypeSize >= .accessibility1 ? .leading : .trailing)
            }
            .padding(.leading, Space.md + 4)
            .padding(.trailing, Space.md)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                if isToday {
                    Capsule()
                        .fill(Color.ink)
                        .frame(width: 4)
                        .padding(.vertical, 6)
                        .padding(.leading, 6)
                }
            }
            .background(isToday ? Color.surfacePressed : Color.clear)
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
                            .foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Advisory

/// "Check the signs on site", beside a little yellow warning diamond. Shown on every freedom
/// camp and every camp whose fee is unknown. Says where the data came from; never says
/// camping is permitted.
struct CampAdvisoryCard: View {
    let text: String
    let source: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            CautionSign()
                .padding(.top, -4)
            VStack(alignment: .leading, spacing: 3) {
                Text(text)
                    .signFont(.heading)
                    .foregroundStyle(Color.ink)
                Text("Freedom camping rules come from council bylaws and change. This is what \(source) data says, not a permit.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.md)
        .background(Color.surfaceRaised, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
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
                    .foregroundStyle(Color.inkSecondary)
                TextField("Add a note, like where to park", text: $draft, axis: .vertical)
                    .font(.body)
                    .foregroundStyle(Color.ink)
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

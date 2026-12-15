import SallyCore
import SwiftUI

/// Reading or saving: what Sally is doing, in words, with Sally herself driving along the
/// road. Saving shows real progress, so she stands where the work has got to; reading has no
/// honest percentage, so she drives across and round again. Under Reduce Motion she waits
/// parked in the middle.
struct ImportWorkingView: View {
    let title: String
    let detail: String
    /// Nil while reading.
    let progress: PinWriteProgress?

    var body: some View {
        VStack(spacing: Space.md) {
            Spacer()
            DrivingSally(fraction: fraction)
                .frame(height: 76)
                .padding(.bottom, Space.sm)
            Text(title)
                .lettering(.heading)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(Motion.crossfade, value: detail)
                .padding(.horizontal, Space.xl)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var fraction: Double? {
        switch progress {
        case nil: nil
        case .matching(let done): 0.08 + done * 0.72
        case .saving: 0.86
        }
    }
}

/// Sally on a flat ink road across the width. With a `fraction` she stands that far along
/// (the road behind her drawn in ink, ahead of her in rule); without one she drives across on
/// a loop, with a little bounce from the road.
private struct DrivingSally: View {
    let fraction: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let vanWidth: CGFloat = 116
    /// Seconds to cross the screen once while reading.
    private let crossing: Double = 3.4

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .bottomLeading) {
                Rectangle()
                    .fill(Color.ruleStrong)
                    .frame(height: 4)
                if let fraction {
                    Rectangle()
                        .fill(Color.textPrimary)
                        .frame(width: width * fraction, height: 4)
                    van(x: (width - vanWidth) * fraction, bounce: 0)
                        .animation(Motion.change, value: fraction)
                } else if reduceMotion {
                    van(x: (width - vanWidth) / 2, bounce: 0)
                } else {
                    TimelineView(.animation) { context in
                        let t = context.date.timeIntervalSinceReferenceDate
                        let phase = t.truncatingRemainder(dividingBy: crossing) / crossing
                        van(x: -vanWidth + (width + vanWidth) * phase, bounce: sin(t * 18) * 0.8)
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func van(x: CGFloat, bounce: CGFloat) -> some View {
        SprinterMark(width: vanWidth)
            .offset(x: x, y: -5 + bounce)
    }
}

/// An export that holds no saved places, or a pick that could not be read: what happened
/// and what to do next, with the two ways forward.
struct ImportProblemView: View {
    let title: String
    let message: String
    let openTakeout: () -> Void
    let chooseAgain: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Space.md) {
                SprinterMark(width: 140, facesLeft: true)
                    .padding(.bottom, Space.xs)
                Text(title)
                    .lettering(.heading)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                SecondaryButton("Open Google Takeout", systemImage: "safari", trailingSymbol: "arrow.up.right", action: openTakeout)
                    .padding(.top, Space.xs)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.xl * 2)
            .padding(.bottom, Space.xl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar {
                InkButton("Choose other files", systemImage: "folder", action: chooseAgain)
            }
        }
    }
}

/// The import landed: Sally parked beside how many came in, where they are, and the nearest
/// few, with the way into Your places.
struct ImportDoneView: View {
    let outcome: ImportOutcome
    let importMore: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(alignment: .lastTextBaseline, spacing: Space.xs) {
                        Text(shown.formatted())
                            .lettering(.display)
                            .contentTransition(.numericText(value: Double(shown)))
                        Text(outcome.total == 1 ? "place is yours" : "places are yours")
                            .lettering(.heading)
                            .foregroundStyle(Color.paperDim)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(outcome.total) \(outcome.total == 1 ? "place is" : "places are") yours")
                    Text(summary)
                        .font(.body)
                        .foregroundStyle(Color.paperDim)
                        .fixedSize(horizontal: false, vertical: true)
                    SprinterMark(width: 132)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, -Space.xs)
                }
                .foregroundStyle(Color.paper)
                .padding(Space.md)
                .padding(.top, Space.xs)
                .background(Color.keyInk, in: .rect(cornerRadius: Radius.panel, style: .continuous))

                if !outcome.nearest.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        SectionHeader("Nearest to you")
                        Card {
                            ForEach(Array(outcome.nearest.enumerated()), id: \.element.id) { index, hit in
                                if index > 0 { CardDivider() }
                                SavedItemRow(hit: hit)
                            }
                        }
                    }
                }

                if outcome.refinable > 0 {
                    Label {
                        Text("Most positions come from Google's place ids and can be a few km out, so their distances read \"about\". With signal, Sally pinpoints them in the background, nearest first.")
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "scope")
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeBacking()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar {
                InkButton("See them", systemImage: "bookmark.fill") { model.show(.search, route: .saved) }
                QuietTextButton("Import more", action: importMore)
            }
        }
        .task { await rollUp() }
    }

    private var summary: String {
        var parts: [String] = []
        if outcome.updated > 0, outcome.inserted > 0 {
            parts.append("\(outcome.inserted.formatted()) new, \(outcome.updated.formatted()) updated.")
        } else if outcome.updated > 0 {
            parts.append("All \(outcome.updated.formatted()) were already in Sally and are updated. Nothing doubled up.")
        }
        var where_ = "\(outcome.newZealand.formatted()) in New Zealand, \(outcome.elsewhere.formatted()) overseas"
        if outcome.unplaced > 0 { where_ += ", \(outcome.unplaced.formatted()) not placed yet" }
        parts.append(where_ + ".")
        return parts.joined(separator: " ")
    }

    /// The total counts up once, ease-out, in about 0.7 s. Straight to the total under
    /// Reduce Motion.
    private func rollUp() async {
        let total = outcome.total
        guard !reduceMotion, total > 1 else {
            shown = total
            return
        }
        let steps = 14
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let eased = 1 - pow(1 - t, 3)
            withAnimation(Motion.numeral) { shown = Int((Double(total) * eased).rounded()) }
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { break }
        }
        shown = total
    }
}

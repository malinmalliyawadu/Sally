import SallyCore
import SwiftUI

/// Reading or saving: what Sally is doing, in words, over a road line. Saving shows real
/// progress (travelled dashes faint, the road ahead bright); reading has no honest
/// percentage, so its centre line streams past instead.
struct ImportWorkingView: View {
    let title: String
    let detail: String
    /// Nil while reading.
    let progress: PinWriteProgress?

    var body: some View {
        VStack(spacing: Space.md) {
            Spacer()
            Text(title)
                .signFont(.heading)
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
            Group {
                switch progress {
                case nil:
                    DrivingRoad()
                case .matching(let fraction):
                    RoadLine(split: 0.1 + fraction * 0.75, thickness: 4, ahead: .ink, behind: .inkFaint)
                        .animation(Motion.change, value: fraction)
                case .saving:
                    RoadLine(split: 0.9, thickness: 4, ahead: .ink, behind: .inkFaint)
                }
            }
            .frame(maxWidth: 220)
            .padding(.vertical, Space.xs)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(Motion.crossfade, value: detail)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, Space.xl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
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
                CautionSign(symbol: "exclamationmark", side: 40)
                    .padding(.bottom, Space.xxs)
                Text(title)
                    .signFont(.heading)
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.body)
                    .foregroundStyle(Color.inkSecondary)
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

/// The import landed: how many, where, and the nearest few, with the way into Saved.
struct ImportDoneView: View {
    let outcome: ImportOutcome
    let importMore: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Label("Imported", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.inkSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(shown.formatted())
                            .signFont(.display)
                            .foregroundStyle(Color.ink)
                            .contentTransition(.numericText(value: Double(shown)))
                        Text(outcome.total == 1 ? "place in Saved" : "places in Saved")
                            .signFont(.heading)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(outcome.total) places in Saved")
                    Text(summary)
                        .font(.body)
                        .foregroundStyle(Color.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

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
                    .foregroundStyle(Color.inkSecondary)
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
                InkButton("See them", systemImage: "bookmark.fill") { model.show(.saved) }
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

import SwiftUI

/// A place's photos to swipe through, full bleed: its lead photo first, then Google's others,
/// then the Commons one (`PlacePictures.others`). Each downloads when it comes near the screen,
/// not before. With more than one, a small glass count says where he is: "2 of 7".
struct PhotoGallery: View {
    let subject: PhotoSubject
    /// The photo on screen, from 0 for the lead.
    @Binding var page: Int
    /// How much of the bottom edge something covers, so the count sits above it.
    var coveredBottom: CGFloat = 0

    @State private var position: Int?

    var body: some View {
        let others = PlacePictures.shared.others(for: subject)
        let count = 1 + others.count
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                PhotoImage(subject: subject)
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(0)
                ForEach(Array(others.enumerated()), id: \.element) { index, item in
                    PhotoImage(item: item)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(index + 1)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollDisabled(count < 2)
        .scrollPosition(id: $position)
        .onChange(of: position) { _, new in page = new ?? 0 }
        .overlay(alignment: .bottomTrailing) {
            if count > 1 {
                Text("\(page + 1) of \(count)")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, Space.xxs + 2)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.trailing, Space.screen)
                    .padding(.bottom, coveredBottom + Space.sm)
                    .contentTransition(.numericText())
                    .animation(Motion.change, value: page)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(count > 1 ? "Photo \(page + 1) of \(count)" : "Photo")
        .accessibilityAddTraits(.isImage)
        .accessibilityAdjustableAction { direction in
            let next = switch direction {
            case .increment: min(page + 1, count - 1)
            case .decrement: max(page - 1, 0)
            @unknown default: page
            }
            withAnimation(Motion.change) { position = next }
        }
    }
}

import SallyCore
import SwiftUI
import UIKit

/// A stay as a print to send: the poster in its paper border, the name on its sky, the nights
/// and dates under it, and "Night 12 in Sally" in the margin.
struct StayShareCard: View {
    let stay: TripLog.Stay
    let light: LandLight
    let art: CGImage
    let now: Date

    /// The art, in points. The card is this plus its paper margins.
    static let artSize = CGSize(width: 360, height: 480)
    static let border: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Image(decorative: art, scale: 3)
                    .resizable()
                    .frame(width: Self.artSize.width, height: Self.artSize.height)
                VStack(alignment: .leading, spacing: 4) {
                    PosterTitle(stay.name, width: Self.artSize.width - 40, maxSize: title.size, maxLines: title.lines)
                        .foregroundStyle(light.titleInk)
                    Text(TripText.nightsAndDates(stay, now: now))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(light.secondaryInk)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
            }
            .frame(width: Self.artSize.width, height: Self.artSize.height)
            .clipped()
            Text("\(stay.nightsLabel) in Sally")
                .font(Font(LetteringCache.ctFont(weight: 800, size: 17)))
                .foregroundStyle(Color.keyInk)
            .padding(.top, 12)
            .padding(.bottom, 2)
        }
        .padding(Self.border)
        .background(Color.paper)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
    }

    private var title: (size: CGFloat, lines: Int) {
        let zone = Self.artSize.height * LandLight.titleZoneBottom(horizon: StayArtwork.horizon)
        return StayPoster.fit(stay.name, width: Self.artSize.width - 40, height: zone - 18 - 24, cap: 72)
    }

    /// Draws the art and renders the card at 3x.
    static func render(stay: TripLog.Stay, light: LandLight, now: Date) async -> UIImage? {
        guard let art = await LandSnapshot.image(subject: stay.posterSubject, light: light, size: artSize, scale: 3, van: 1),
              !Task.isCancelled else { return nil }
        let renderer = ImageRenderer(content: StayShareCard(stay: stay, light: light, art: art, now: now))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage else { return nil }
        #if DEBUG
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
           let data = image.pngData() {
            // For checking the shared image by eye: Caches/trip-share.png in the app's container.
            try? data.write(to: caches.appendingPathComponent("trip-share.png"), options: .atomic)
        }
        #endif
        return image
    }
}

import SwiftUI

/// A bundled photo, filling its frame. Flat ink until it has decoded, then a short fade.
/// Show `PhotoCredit` wherever the photo is the main thing on screen.
struct PhotoImage: View {
    let photo: PlacePhoto
    /// The longest side to decode, in pixels. The files are 960 wide.
    var maxPixels = 1440

    @State private var image: UIImage?

    var body: some View {
        Color.keyInkRule
            .overlay {
                if let image = image ?? PhotoCatalog.shared.cached(photo, maxPixels: maxPixels) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: photo) {
                let loaded = await PhotoCatalog.shared.image(photo, maxPixels: maxPixels)
                withAnimation(Motion.crossfade) { image = loaded }
            }
    }
}

/// The credit owed under a photo, linking to its page on Wikimedia Commons.
struct PhotoCredit: View {
    let photo: PlacePhoto
    var color: Color = .textSecondary

    var body: some View {
        if let url = URL(string: photo.page) {
            Link(destination: url) {
                Text("Photo: \(photo.credit)")
                    .font(.caption)
                    .foregroundStyle(color)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: HitTarget.minimum)
                    .contentShape(.rect)
            }
            .accessibilityHint("Opens the photo on Wikimedia Commons")
        }
    }
}

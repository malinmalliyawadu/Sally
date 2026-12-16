import SallyCore
import SwiftUI

/// A place's photo, filling its frame. Flat ink until it has decoded, then a short fade.
/// It decodes at the size it is shown, from its frame and the screen's scale.
///
/// Given a `PhotoSubject` it shows the place's lead photo, which `PlacePictures` decides for the
/// session: Google's when there is one in time, else the bundled Commons photo. Given a
/// `PhotoItem` or a `PlacePhoto` it shows that one. Show `PhotoCredit` wherever the photo is
/// the main thing on screen; a small one may go uncredited, since the credited one is a tap away.
struct PhotoImage: View {
    private let source: Source

    init(subject: PhotoSubject) { source = .subject(subject) }
    init(item: PhotoItem) { source = .item(item) }
    init(photo: PlacePhoto) { source = .item(.bundled(photo)) }

    @Environment(\.displayScale) private var displayScale
    @State private var size: CGSize = .zero
    @State private var image: UIImage?

    private enum Source: Hashable {
        case subject(PhotoSubject)
        case item(PhotoItem)
    }

    /// The photo as soon as it is known without waiting.
    private var known: PhotoItem? {
        switch source {
        case .item(let item): item
        case .subject(let subject): PlacePictures.shared.lead[subject.place.id]
        }
    }

    private var maxPixels: Int {
        PhotoCatalog.pixelsToFill(width: known?.width, height: known?.height, size: size, scale: displayScale)
    }

    var body: some View {
        Color.keyInkRule
            .overlay {
                if let image = image ?? cached {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .task(id: Decode(source: source, maxPixels: maxPixels)) {
                guard size.width > 0, size.height > 0 else { return }
                let item: PhotoItem?
                switch source {
                case .item(let given): item = given
                case .subject(let subject): item = await PlacePictures.shared.lead(for: subject)
                }
                guard let item, let picture = await PlacePictures.shared.picture(for: item), !Task.isCancelled else { return }
                let pixels = PhotoCatalog.pixelsToFill(width: item.width, height: item.height, size: size, scale: displayScale)
                let loaded = await PhotoCatalog.shared.image(picture, maxPixels: pixels)
                if image == nil {
                    withAnimation(Motion.crossfade) { image = loaded }
                } else {
                    image = loaded
                }
            }
    }

    private var cached: UIImage? {
        guard let known, maxPixels > 0, let picture = PlacePictures.shared.pictureIfLoaded(known) else { return nil }
        return PhotoCatalog.shared.cached(picture, maxPixels: maxPixels)
    }

    private struct Decode: Equatable {
        let source: Source
        let maxPixels: Int
    }
}

extension View {
    /// Asks Google, for free, which photos this place has while the view is on screen, so the
    /// detail opened from it can show them. See `PlacePictures.prefetch`.
    func prefetchesPhoto(of place: Place?) -> some View {
        task(id: place?.id) {
            if let place { PlacePictures.shared.prefetch(place) }
        }
    }
}

/// The credit owed under a photo, linking to where it came from: the photo's page on Wikimedia
/// Commons, or the photo on Google Maps. Holds its line while the photo is being decided, so
/// nothing under it moves.
struct PhotoCredit: View {
    private let source: Source
    private let color: Color

    init(subject: PhotoSubject, color: Color = .textSecondary) {
        source = .subject(subject)
        self.color = color
    }

    init(item: PhotoItem, color: Color = .textSecondary) {
        source = .item(item)
        self.color = color
    }

    private enum Source {
        case subject(PhotoSubject)
        case item(PhotoItem)
    }

    private var item: PhotoItem? {
        switch source {
        case .item(let item): item
        case .subject(let subject):
            PlacePictures.shared.lead[subject.place.id]
                ?? (GooglePlaces.shared.isEnabled ? nil : subject.bundled.map(PhotoItem.bundled))
        }
    }

    var body: some View {
        if let item {
            let label = Text(item.credit)
                .font(.caption)
                .foregroundStyle(color)
                .multilineTextAlignment(.leading)
                .frame(minHeight: HitTarget.minimum)
                .contentShape(.rect)
            if let url = item.link {
                Link(destination: url) { label }
                    .accessibilityHint(item.linkHint)
            } else {
                label
            }
        } else {
            Color.clear.frame(height: HitTarget.minimum)
        }
    }
}

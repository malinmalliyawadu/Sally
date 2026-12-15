import SallyCore
import SwiftUI
import UIKit

/// What stands at the top of a detail screen.
enum DetailArt: Hashable {
    /// A photo of the place, Google's or its bundled one, credited under it.
    case photo(PhotoSubject)
    /// The place's own poster: the land as seen from that spot, in the light right now.
    case poster(id: String, coordinate: Coordinate)
    /// Nowhere to draw from, such as a pin that is not placed yet: flat ink.
    case blank

    /// A photo of a dataset place when there is one, otherwise its poster. Read once when the
    /// screen opens, so a photo Google finds later never swaps the art under him.
    static func forPlace(_ place: Place) -> DetailArt {
        if let subject = PhotoSubject.forPlace(place) { return .photo(subject) }
        return .poster(id: place.id, coordinate: place.coordinate)
    }
}

/// The one anatomy every detail screen shares, whatever the place is.
///
/// 1. The art, full bleed under the status bar and about 55 percent of the screen: a photo,
///    with the name on a solid panel that overlaps its bottom edge and the photographer
///    credited right under it, or the place's own poster with the name lettered on its sky.
///    Under the name, what it is and how far.
///    Pulled down, the art stretches; scrolled, it moves away at half speed (no parallax
///    under Reduce Motion).
/// 2. Everything else, on the quiet ground, in `content`.
/// 3. The `bottom` bar, pinned: the one flame Directions button.
///
/// The navigation bar is clear over the art, so the back button sits on it. Once the art has
/// scrolled away the name comes into the bar and the content fades and blurs away under it;
/// over the art there is no edge at all.
struct DetailScaffold<Content: View, Bottom: View>: View {
    let name: String
    /// What it is and where, under the name: "Waterfall, Taupō".
    let kindLine: String?
    let art: DetailArt
    /// How far and how long a drive, set under the name. Nil before there is an origin.
    var distance: DetailDistance?
    let now: Date
    /// A `.id` inside `content` to scroll to on first appearance (`-sallyScrollTo`).
    var scrollTo: String?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let bottom: () -> Bottom

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pastArt = false
    @State private var photoIsDarkAtTop: Bool?
    /// The photo on screen in the header's gallery, from 0 for the lead.
    @State private var photoPage = 0
    @State private var scrolledToTarget = false

    /// How far a photo's title panel reaches up over the photo.
    private static var overlap: CGFloat { 44 }

    var body: some View {
        GeometryReader { outer in
            let screenHeight = outer.size.height + outer.safeAreaInsets.top + outer.safeAreaInsets.bottom
            let artHeight = (screenHeight * 0.55).rounded()
            let topInset = outer.safeAreaInsets.top
            page(screenHeight: screenHeight, artHeight: artHeight, topInset: topInset, width: outer.size.width)
        }
        .background(Color.ground)
        .barTitle(pastArt ? name : "")
        .toolbarColorScheme(pastArt ? nil : artScheme, for: .navigationBar)
        .statusBarInk(on: pastArt ? nil : artScheme)
        .safeAreaBar(edge: .bottom, spacing: 0, content: bottom)
        .task(id: PhotoOnScreen(art: art, page: photoPage)) { await measurePhoto() }
    }

    private func page(screenHeight: CGFloat, artHeight: CGFloat, topInset: CGFloat, width: CGFloat) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(width: width, artHeight: artHeight, topInset: topInset)
                    content()
                        .padding(.horizontal, Space.screen)
                        .padding(.top, Space.lg)
                        .padding(.bottom, Space.xl)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.ground)
                }
            }
            .scrollIndicators(.hidden)
            .softScrollEdges()
            .scrollEdgeEffectHidden(!pastArt, for: .top)
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y > artHeight - topInset
            } action: { _, isPast in
                withAnimation(Motion.change) { pastArt = isPast }
            }
            .task {
                guard !scrolledToTarget, let scrollTo else { return }
                scrolledToTarget = true
                try? await Task.sleep(for: .milliseconds(400))
                // The scroll view runs under the bars, so land the section just below them.
                reader.scrollTo(scrollTo, anchor: UnitPoint(x: 0, y: (topInset + Space.xs) / screenHeight))
            }
        }
    }

    // MARK: Header

    @ViewBuilder
    private func header(width: CGFloat, artHeight: CGFloat, topInset: CGFloat) -> some View {
        switch art {
        case .photo(let photo):
            VStack(alignment: .leading, spacing: 0) {
                artLayer(height: artHeight, hidden: false) {
                    PhotoGallery(subject: photo, page: $photoPage, coveredBottom: Self.overlap)
                }
                titlePanel(width: width)
                    .padding(.horizontal, Space.screen)
                    .padding(.top, -Self.overlap)
                    .background(alignment: .bottom) {
                        // Ground under the part of the panel below the photo, so the photo
                        // moving at half speed never shows beside it.
                        Color.ground.padding(.top, Self.overlap)
                    }
                Group {
                    if let item = photoItem(photo) {
                        PhotoCredit(item: item)
                    } else {
                        PhotoCredit(subject: photo)
                    }
                }
                    .padding(.horizontal, Space.screen + Space.xxs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.ground)
            }
        case .poster(let id, let coordinate):
            let light = DetailPoster.light(at: coordinate, date: now)
            ZStack(alignment: .topLeading) {
                artLayer(height: artHeight) {
                    DetailPoster(id: id, name: name, coordinate: coordinate, light: light)
                }
                posterTitle(width: width, title: light.titleInk, secondary: light.secondaryInk)
                    .padding(.top, topInset + Space.xs)
            }
            .frame(height: artHeight, alignment: .top)
        case .blank:
            ZStack(alignment: .topLeading) {
                artLayer(height: artHeight) { Color.keyInk }
                posterTitle(width: width, title: .paper, secondary: .paperDim)
                    .padding(.top, topInset + Space.xs)
            }
            .frame(height: artHeight, alignment: .top)
        }
    }

    /// The art at its resting height, stretched when pulled down and moving away at half
    /// speed when scrolled.
    private func artLayer<Art: View>(height: CGFloat, hidden: Bool = true, @ViewBuilder art: () -> Art) -> some View {
        let parallax = !reduceMotion
        return art()
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipped()
            .visualEffect { content, geometry in
                let y = geometry.frame(in: .scrollView).minY
                let pull = max(0, y)
                let shift = y > 0 ? -y : (parallax ? -y / 2 : 0)
                return content
                    .scaleEffect((height + pull) / height, anchor: .top)
                    .offset(y: shift)
            }
            .accessibilityHidden(hidden)
    }

    /// The name lettered on a poster's sky.
    private func posterTitle(width: CGFloat, title: Color, secondary: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            PosterTitle(name, width: width - Space.screen * 2, maxSize: 72)
                .foregroundStyle(title)
            if let kindLine {
                Text(kindLine)
                    .font(.headline)
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let distance {
                distance.inks(title, secondary)
            }
        }
        .padding(.horizontal, Space.screen)
        .artTypeLimit()
    }

    /// The name on a solid panel that overlaps the bottom edge of a photo.
    private func titlePanel(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            PosterTitle(name, width: width - (Space.screen + Space.md) * 2, maxSize: 68)
                .foregroundStyle(Color.textPrimary)
            if let kindLine {
                Text(kindLine)
                    .font(.headline)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let distance {
                distance
            }
        }
        .padding(Space.md)
        .padding(.top, Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.panel, in: .rect(cornerRadius: Radius.panel, style: .continuous))
        .artTypeLimit()
    }

    // MARK: Status bar over the art

    /// Light status bar and back button over dark art, dark over light art.
    private var artScheme: ColorScheme? {
        switch art {
        case .photo: photoIsDarkAtTop.map { $0 ? .dark : .light }
        case .poster(_, let coordinate): DetailPoster.light(at: coordinate, date: now).isDark ? .dark : .light
        case .blank: .dark
        }
    }

    /// The gallery's photo on screen once its lead is decided; nil before.
    private func photoItem(_ subject: PhotoSubject) -> PhotoItem? {
        let pictures = PlacePictures.shared
        guard let lead = pictures.lead[subject.place.id] else { return nil }
        let others = pictures.others(for: subject)
        return photoPage == 0 || photoPage > others.count ? lead : others[photoPage - 1]
    }

    private struct PhotoOnScreen: Hashable {
        let art: DetailArt
        let page: Int
    }

    private func measurePhoto() async {
        guard case .photo(let subject) = art else { return }
        let lead = await PlacePictures.shared.lead(for: subject)
        guard let item = photoItem(subject) ?? lead, let picture = await PlacePictures.shared.picture(for: item),
              let image = await PhotoCatalog.shared.image(picture, maxPixels: 240) else { return }
        photoIsDarkAtTop = PhotoTone.isDarkAtTop(image)
    }
}

/// Reads how light the top of a photo is, where the status bar and back button sit on it.
enum PhotoTone {
    /// True when the top tenth of the image averages darker than mid grey.
    static func isDarkAtTop(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return true }
        let band = CGRect(x: 0, y: 0, width: cg.width, height: max(1, cg.height / 10))
        guard let top = cg.cropping(to: band) else { return true }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drew = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(top, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drew else { return true }
        let luminance = 0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])
        return luminance < 140
    }
}

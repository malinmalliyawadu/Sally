import SallyCore
import SwiftUI

/// Every photo Sally carries, A to Z by place: the picture, where it is, who took it, the
/// licence, and a link to its page on Wikimedia Commons.
struct PhotoCreditsView: View {
    @Environment(AppModel.self) private var model

    /// How many distinct Commons images Sally carries.
    static var imageCount: Int { Set(PhotoCatalog.shared.photos.map(\.page)).count }

    var body: some View {
        let credits = credits
        List {
            Text("\(credits.count.formatted()) photos from Wikimedia Commons, each under its own open licence. Thank you to everyone who took them.")
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            ForEach(credits, id: \.photo.file) { credit in
                PhotoCreditRow(photo: credit.photo, placeName: credit.placeName)
                    .listRowBackground(Color.ground)
                    .listRowSeparatorTint(Color.rule)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 68 }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollEdgeBacking()
        .background(Color.ground)
        .barTitle("Photo credits")
    }

    /// One row per Commons image: two places can share a picture (a track and the sight
    /// on it), and the photographer is credited once.
    private var credits: [(photo: PlacePhoto, placeName: String)] {
        var seen = Set<String>()
        return PhotoCatalog.shared.photos
            .map { ($0, model.place(id: $0.placeID)?.name ?? "A place in New Zealand") }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
            .filter { seen.insert($0.0.page).inserted }
    }
}

private struct PhotoCreditRow: View {
    let photo: PlacePhoto
    let placeName: String

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL(string: photo.page) { openURL(url) }
        } label: {
            HStack(spacing: Space.sm) {
                PhotoImage(photo: photo, maxPixels: 168)
                    .frame(width: 56, height: 56)
                    .clipShape(.rect(cornerRadius: Radius.thumb, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(placeName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                    Text(photo.author)
                        .font(.subheadline)
                        .foregroundStyle(Color.textPrimary)
                    Text(photo.licence)
                        .font(.footnote)
                        .foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Space.xxs)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the photo on Wikimedia Commons")
    }
}

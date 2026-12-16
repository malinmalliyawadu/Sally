import SallyCore
import SwiftUI

/// A pictogram: a solid ink spot with a paper SF Symbol, like a spot colour on a printed map.
///
/// ```swift
/// ServiceTile(symbol: Essential.shower.symbolName, size: .md)
/// ServiceTile(symbol: place.symbolName)                 // .sm, for list rows
/// ServiceTile(symbol: "tent.fill", tone: .lamp)         // a camp after dark
/// ```
/// Decorative: it hides itself from VoiceOver, so the row it sits in must say what it is.
struct ServiceTile: View {
    enum Size: CaseIterable {
        /// 42 pt, list rows.
        case sm
        /// 52 pt, cards and strips.
        case md
        /// 64 pt, detail headers.
        case lg

        var side: CGFloat {
            switch self {
            case .sm: 42
            case .md: 52
            case .lg: 64
            }
        }

        var glyph: CGFloat {
            switch self {
            case .sm: 18
            case .md: 22
            case .lg: 28
            }
        }

        var textStyle: Font.TextStyle {
            switch self {
            case .sm: .body
            case .md: .title3
            case .lg: .title
            }
        }
    }

    enum Tone {
        /// Ink spot, paper glyph. Lifts itself off dark panels.
        case ink
        /// Paper spot, ink glyph, for `keyInk` panels.
        case paper
        /// Sunlight spot, ink glyph: lit, or the current one.
        case lamp
        /// Flame spot, paper glyph: selected on the map.
        case selected
    }

    let symbol: String
    var size: Size = .sm
    var tone: Tone = .ink

    @ScaledMetric private var scale: CGFloat

    init(symbol: String, size: Size = .sm, tone: Tone = .ink) {
        self.symbol = symbol
        self.size = size
        self.tone = tone
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: size.textStyle)
    }

    var body: some View {
        // Grows with Dynamic Type, but only so far: it is a pictogram, not text.
        let factor = min(scale, 1.35)
        Image(systemName: symbol)
            .font(.system(size: size.glyph * factor, weight: .bold))
            .foregroundStyle(glyphColor)
            .frame(width: size.side * factor, height: size.side * factor)
            .background(spotColor, in: .circle)
            .accessibilityHidden(true)
    }

    private var spotColor: Color {
        switch tone {
        case .ink: Color(light: 0x143B4E, dark: 0x33606F)
        case .paper: .paper
        case .lamp: .sunlight
        case .selected: .flame
        }
    }

    private var glyphColor: Color {
        switch tone {
        case .ink, .selected: .paper
        case .paper, .lamp: .keyInk
        }
    }
}

/// What a place looks like in a list row or card: its photo when Sally has one, else its
/// pictogram. Rows never pick a tile themselves; they ask for the place's.
struct PlaceTile: View {
    let place: Place?
    /// For a pin with no place in the dataset: its list pictogram.
    var fallbackSymbol = "mappin"
    var size: ServiceTile.Size = .sm

    var body: some View {
        // The photo and the spot share one box, so names line up down a mixed list.
        Group {
            if let place, let photo = PhotoCatalog.shared.photo(for: place.id) {
                PhotoImage(subject: PhotoSubject(place: place, bundled: photo))
                    .clipShape(.rect(cornerRadius: side * 0.26, style: .continuous))
            } else {
                ServiceTile(symbol: symbol, size: size)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// The box a row keeps for its tile: `CardDivider` lines up with the text after it.
    static let rowSide: CGFloat = 46

    private var side: CGFloat {
        switch size {
        case .sm: Self.rowSide
        case .md: 64
        case .lg: 88
        }
    }

    private var symbol: String {
        guard let place else { return fallbackSymbol }
        return place.kind.isDiscovery ? place.discoverySymbol : place.symbolName
    }
}

extension PlaceTile {
    /// A saved thing: its place's tile, or its list pictogram for his own pins.
    init(item: SavedItem, size: ServiceTile.Size = .sm) {
        self.init(place: item.place, fallbackSymbol: item.symbol, size: size)
    }
}

#Preview("Service tiles") {
    HStack(spacing: 16) {
        ForEach(ServiceTile.Size.allCases, id: \.self) { size in
            ServiceTile(symbol: "shower.fill", size: size)
        }
        ServiceTile(symbol: "tent.fill", size: .md, tone: .lamp)
        ServiceTile(symbol: "fuelpump.fill", size: .md, tone: .selected)
    }
    .padding()
    .background(Color.ground)
}

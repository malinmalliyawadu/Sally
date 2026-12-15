import SwiftUI

/// A motorist-services pictogram: blue square, white keyline inset from the edge with its own
/// concentric radius, white SF Symbol. Blue is reserved for these tiles.
///
/// ```swift
/// ServiceTile(symbol: Essential.shower.symbolName, size: .md)
/// ServiceTile(symbol: place.symbolName)          // .sm, for list rows
/// ```
/// Decorative: it hides itself from VoiceOver, so the row it sits in must say what it is.
struct ServiceTile: View {
    enum Size: CaseIterable {
        /// 32 pt, list rows.
        case sm
        /// 44 pt, sign board rows.
        case md
        /// 64 pt, detail headers.
        case lg

        var side: CGFloat {
            switch self {
            case .sm: 32
            case .md: 44
            case .lg: 64
            }
        }

        var radius: CGFloat {
            switch self {
            case .sm: 7
            case .md: 9
            case .lg: 13
            }
        }

        var keylineInset: CGFloat {
            switch self {
            case .sm: 2.5
            case .md: 3
            case .lg: 4
            }
        }

        var keylineWidth: CGFloat {
            switch self {
            case .sm: 1.25
            case .md: 1.5
            case .lg: 2
            }
        }

        var glyph: CGFloat {
            switch self {
            case .sm: 14
            case .md: 20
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

    let symbol: String
    var size: Size = .sm

    @ScaledMetric private var scale: CGFloat = 1

    init(symbol: String, size: Size = .sm) {
        self.symbol = symbol
        self.size = size
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: size.textStyle)
    }

    var body: some View {
        // Tiles grow with Dynamic Type, but only so far: they are pictograms, not text.
        let factor = min(scale, 1.35)
        let side = size.side * factor
        let inset = size.keylineInset * factor
        let radius = size.radius * factor
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.signBlue)
            RoundedRectangle(cornerRadius: Radius.concentric(radius, inset: inset), style: .continuous)
                .strokeBorder(Color.signWhite, lineWidth: size.keylineWidth * factor)
                .padding(inset)
            Image(systemName: symbol)
                .font(.system(size: size.glyph * factor, weight: .bold))
                .foregroundStyle(Color.signWhite)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

#Preview("Service tiles") {
    HStack(spacing: 16) {
        ForEach(ServiceTile.Size.allCases, id: \.self) { size in
            ServiceTile(symbol: "shower.fill", size: size)
        }
        ServiceTile(symbol: "fuelpump.fill", size: .md)
        ServiceTile(symbol: "spigot.fill", size: .md)
    }
    .padding()
    .background(Color.surface)
}

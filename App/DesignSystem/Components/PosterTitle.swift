import CoreText
import SwiftUI

/// The name on a poster: one or two lines of the heaviest lettering, set as large as the
/// width allows. Short names shout ("Taupō"), long ones break where they fit best.
///
/// ```swift
/// PosterTitle("Huka Falls", width: proxy.size.width - 40)
///     .foregroundStyle(light.titleInk)
/// ```
struct PosterTitle: View {
    let text: String
    let width: CGFloat
    var maxSize: CGFloat
    var maxLines: Int

    init(_ text: String, width: CGFloat, maxSize: CGFloat = 116, maxLines: Int = 2) {
        self.text = text
        self.width = width
        self.maxSize = maxSize
        self.maxLines = maxLines
    }

    var body: some View {
        let fit = PosterFit.fit(text, width: width, maxSize: maxSize, maxLines: maxLines)
        let font = Font(LetteringCache.ctFont(weight: 900, size: fit.size))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(fit.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(font)
                    .tracking(fit.size * PosterFit.tracking)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: fit.size * PosterFit.leading)
            }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Works out the line breaks and the size for a poster name. Pure, and cached, since the same
/// few names are asked for on every frame of a swipe.
enum PosterFit {
    struct Fit: Equatable {
        let lines: [String]
        let size: CGFloat
    }

    /// Line height as a share of the size: tight, so two lines read as one shape.
    static let leading: CGFloat = 0.9
    /// Tracking as a share of the size.
    static let tracking: CGFloat = -0.02

    private struct Key: Hashable {
        let text: String
        let width: CGFloat
        let maxSize: CGFloat
        let maxLines: Int
    }

    private static var cache: [Key: Fit] = [:]

    static func fit(_ text: String, width: CGFloat, maxSize: CGFloat, maxLines: Int) -> Fit {
        let key = Key(text: text, width: width.rounded(), maxSize: maxSize, maxLines: maxLines)
        if let hit = cache[key] { return hit }
        let words = text.split(separator: " ").map(String.init)
        var best = Fit(lines: [text], size: size(for: [text], width: width, maxSize: maxSize))
        if maxLines > 1, words.count > 1 {
            for lines in breaks(words, into: maxLines) {
                let size = size(for: lines, width: width, maxSize: maxSize)
                // A second line has to earn its height: it must make the name clearly bigger.
                if size > best.size * 1.12 { best = Fit(lines: lines, size: size) }
            }
        }
        cache[key] = best
        return best
    }

    /// Every way to set the words on two to `count` lines.
    private static func breaks(_ words: [String], into count: Int) -> [[String]] {
        var result: [[String]] = []
        for cut in 1..<words.count {
            let head = words[..<cut].joined(separator: " ")
            let rest = Array(words[cut...])
            result.append([head, rest.joined(separator: " ")])
            if count > 2, rest.count > 1 {
                result += breaks(rest, into: count - 1).map { [head] + $0 }
            }
        }
        return result
    }

    private static func size(for lines: [String], width: CGFloat, maxSize: CGFloat) -> CGFloat {
        let reference: CGFloat = 100
        let font = LetteringCache.ctFont(weight: 900, size: reference)
        let widest = lines.map { line -> CGFloat in
            let attributed = NSAttributedString(string: line, attributes: [.font: font, .kern: reference * tracking])
            return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)
        }.max() ?? reference
        return min(maxSize, (width / widest * reference * 0.985).rounded(.down))
    }
}

#Preview("Poster titles") {
    VStack(alignment: .leading, spacing: 28) {
        ForEach(["Taupō", "Huka Falls", "Tongariro Alpine Crossing", "Aoraki / Mount Cook", "Whakapapaiti Hut"], id: \.self) {
            PosterTitle($0, width: 360)
        }
    }
    .foregroundStyle(Color.keyInk)
    .padding()
    .background(Color.paper)
}

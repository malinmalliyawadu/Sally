import CoreText
import SwiftUI
import UIKit

/// Poster lettering: Gabarito, a soft heavy geometric face, set like the one big word on a
/// travel poster.
///
/// It is set only for titles, place names that head a screen or card, and figures.
/// Everything else uses SF Pro through the system text styles.
///
/// Each style is built from the bundled variable font with an explicit `wght` axis value and
/// tabular numerals, so distances never jitter as they roll. Sizes scale with Dynamic Type
/// through `UIFontMetrics`, relative to the text style named in each case. The fitted names
/// on posters are `PosterTitle`.
///
/// ```swift
/// Text("Taupō").lettering(.title)
/// Text("2.4").lettering(.distance)
/// ```
enum Lettering: CaseIterable, Sendable {
    /// Screen titles. 38 pt, 900.
    case title
    /// Section titles on quiet surfaces. 23 pt, 800.
    case heading
    /// The name of a place on a card or panel. 22 pt, 800.
    case legend
    /// Big figures on panels and posters. 30 pt, 800.
    case distance
    /// Unit beside a big figure. 16 pt, 700.
    case distanceUnit
    /// Distance numerals in list rows. 21 pt, 800.
    case rowDistance
    /// Unit beside a row distance. 14 pt, 700.
    case rowDistanceUnit
    /// Short figures in strips, for example "2 h 14". 22 pt, 800.
    case figure
    /// Words on chips and small buttons. 16 pt, 700.
    case label
    /// One hero figure on a screen: a logged diesel price, nights in Sally. 60 pt, 900.
    case display

    var baseSize: CGFloat {
        switch self {
        case .title: 38
        case .heading: 23
        case .legend: 22
        case .distance: 30
        case .distanceUnit: 16
        case .rowDistance: 21
        case .rowDistanceUnit: 14
        case .figure: 22
        case .label: 16
        case .display: 60
        }
    }

    /// Value on the font's `wght` axis.
    var weight: CGFloat {
        switch self {
        case .title, .display: 900
        case .heading, .legend, .distance, .rowDistance, .figure: 800
        case .distanceUnit, .rowDistanceUnit, .label: 700
        }
    }

    var textStyle: UIFont.TextStyle {
        switch self {
        case .title, .display: .largeTitle
        case .heading, .legend: .title3
        case .distance: .title1
        case .distanceUnit, .label: .subheadline
        case .rowDistance, .figure: .title3
        case .rowDistanceUnit: .footnote
        }
    }

    /// Optical tracking: tighten the large settings a touch, leave small ones alone.
    var tracking: CGFloat {
        switch self {
        case .title: -0.6
        case .distance: -0.4
        case .display: -1.2
        default: 0
        }
    }

    /// The point size for a Dynamic Type setting.
    func size(for dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFontMetrics(forTextStyle: textStyle).scaledValue(for: baseSize, compatibleWith: traits)
    }

    func font(for dynamicTypeSize: DynamicTypeSize) -> Font {
        Font(LetteringCache.ctFont(weight: weight, size: size(for: dynamicTypeSize).rounded(.toNearestOrEven)))
    }
}

/// Builds and caches CoreText instances of the variable font.
enum LetteringCache {
    /// PostScript name of the default instance of the bundled `Gabarito[wght].ttf`.
    static let postScriptName = "Gabarito-Regular"
    private static let wghtAxis = 0x7767_6874 // 'wght'

    private struct Key: Hashable {
        let weight: CGFloat
        let size: CGFloat
    }

    private static var cache: [Key: CTFont] = [:]

    static func ctFont(weight: CGFloat, size: CGFloat) -> CTFont {
        let key = Key(weight: weight, size: size)
        if let cached = cache[key] { return cached }
        let tabular: [CFString: Any] = [
            kCTFontFeatureTypeIdentifierKey: kNumberSpacingType,
            kCTFontFeatureSelectorIdentifierKey: kMonospacedNumbersSelector,
        ]
        let attributes: [CFString: Any] = [
            kCTFontNameAttribute: postScriptName,
            kCTFontVariationAttribute: [wghtAxis: weight],
            kCTFontFeatureSettingsAttribute: [tabular],
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        cache[key] = font
        return font
    }

    /// True when the bundled font is registered. A missing font silently falls back to SF,
    /// so DEBUG builds assert on it at launch.
    static var isAvailable: Bool {
        let font = ctFont(weight: 700, size: 17)
        return (CTFontCopyFamilyName(font) as String) == "Gabarito"
    }
}

private struct LetteringModifier: ViewModifier {
    let style: Lettering
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content
            .font(style.font(for: dynamicTypeSize))
            .tracking(style.tracking)
    }
}

extension DynamicTypeSize {
    /// The largest text size art and the panels on it follow. See `artTypeLimit()`.
    static let artLimit: DynamicTypeSize = .xxxLarge
}

extension View {
    /// The type rule for art: posters, the map's panels and cards, and screen titles.
    ///
    /// These set a big name beside SF captions that sit under it. Above `artLimit` the name
    /// can no longer grow, and capping it alone would let its captions outgrow it, so the
    /// whole surface stops growing there as one piece. Lists, details and settings keep the
    /// full accessibility range.
    func artTypeLimit() -> some View {
        dynamicTypeSize(...DynamicTypeSize.artLimit)
    }

    /// Sets a style from the Gabarito scale. See `Lettering`.
    func lettering(_ style: Lettering) -> some View {
        modifier(LetteringModifier(style: style))
    }
}

#Preview("Lettering scale") {
    VStack(alignment: .leading, spacing: 12) {
        Text("Near Taupō").lettering(.title)
        Text("More showers").lettering(.heading)
        Text("Snap Fitness Taupō").lettering(.legend)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("12.4").lettering(.distance)
            Text("km").lettering(.distanceUnit)
        }
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("850").lettering(.rowDistance)
            Text("m").lettering(.rowDistanceUnit)
        }
        Text("2 h 14").lettering(.figure)
        Text("Members only").lettering(.label)
        Text("1111 / 8888 tabular").lettering(.rowDistance)
    }
    .foregroundStyle(Color.textPrimary)
    .padding()
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.ground)
}

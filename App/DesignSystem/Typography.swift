import CoreText
import SwiftUI
import UIKit

/// Sign legend type: Overpass, the Highway Gothic descendant NZ signs use.
///
/// Overpass is set only for sign legends (place names on boards, distances, screen titles).
/// Everything else uses SF Pro through the system text styles.
///
/// Each style is built from the bundled variable font with an explicit `wght` axis value, so
/// weights 600 to 800 are exact, and with tabular numerals switched on so distances never
/// jitter as they roll. Sizes scale with Dynamic Type through `UIFontMetrics`, relative to the
/// text style named in each case.
///
/// ```swift
/// Text("Taupō").signFont(.title)
/// Text("2.4").signFont(.distance)
/// ```
enum SignType: CaseIterable, Sendable {
    /// Screen titles, "Near Taupō". 34 pt, 800.
    case title
    /// Section titles on quiet surfaces. 21 pt, 700.
    case heading
    /// Destination names on the sign board. 21 pt, 700.
    case legend
    /// Big distance numerals on the sign board. 30 pt, 800.
    case distance
    /// Unit beside a board distance. 15 pt, 700.
    case distanceUnit
    /// Distance numerals in list rows. 20 pt, 700.
    case rowDistance
    /// Unit beside a row distance. 13 pt, 700.
    case rowDistanceUnit
    /// Short figures in strips and plates, for example "2 h 14". 22 pt, 700.
    case figure
    /// Small sign legend on chips and plates. 15 pt, 600.
    case label
    /// One hero figure on a screen: a logged diesel price, a price being typed. 56 pt, 800.
    case display

    var baseSize: CGFloat {
        switch self {
        case .title: 34
        case .heading: 21
        case .legend: 21
        case .distance: 30
        case .distanceUnit: 15
        case .rowDistance: 20
        case .rowDistanceUnit: 13
        case .figure: 22
        case .label: 15
        case .display: 56
        }
    }

    /// Value on the font's `wght` axis.
    var weight: CGFloat {
        switch self {
        case .title, .distance, .display: 800
        case .heading, .legend, .distanceUnit, .rowDistance, .rowDistanceUnit, .figure: 700
        case .label: 600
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
        Font(SignFontCache.ctFont(weight: weight, size: size(for: dynamicTypeSize).rounded(.toNearestOrEven)))
    }
}

/// Builds and caches CoreText instances of the variable font.
enum SignFontCache {
    /// PostScript name of the default instance of the bundled `Overpass[wght].ttf`.
    static let postScriptName = "Overpass-Regular"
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
        return (CTFontCopyFamilyName(font) as String) == "Overpass"
    }
}

private struct SignFontModifier: ViewModifier {
    let style: SignType
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content
            .font(style.font(for: dynamicTypeSize))
            .tracking(style.tracking)
    }
}

extension DynamicTypeSize {
    /// The largest text size sign surfaces follow. See `signTypeLimit()`.
    static let signLimit: DynamicTypeSize = .xxxLarge
}

extension View {
    /// The type rule for sign surfaces: sign boards (green, blue, brown, and the detail
    /// headers built from them), screen titles with their origin line, and the Now header.
    ///
    /// These set an Overpass legend beside SF captions, facts and labels that sit under it.
    /// Above `signLimit` the legend can no longer grow (a place name would break mid-word
    /// in the column beside its tile), and capping the legend alone lets every caption
    /// outgrow it, which inverts the hierarchy. So the whole surface stops growing at
    /// `signLimit` as one piece, and its hierarchy holds at every size. Lists, details and
    /// settings around them keep the full accessibility range.
    func signTypeLimit() -> some View {
        dynamicTypeSize(...DynamicTypeSize.signLimit)
    }

    /// Sets a sign legend style from the Overpass scale. See `SignType`.
    func signFont(_ style: SignType) -> some View {
        modifier(SignFontModifier(style: style))
    }
}

#Preview("Sign type scale") {
    VStack(alignment: .leading, spacing: 12) {
        Text("Near Taupō").signFont(.title)
        Text("More showers").signFont(.heading)
        Text("Snap Fitness Taupō").signFont(.legend)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("12.4").signFont(.distance)
            Text("km").signFont(.distanceUnit)
        }
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("850").signFont(.rowDistance)
            Text("m").signFont(.rowDistanceUnit)
        }
        Text("2 h 14").signFont(.figure)
        Text("Members only").signFont(.label)
        Text("1111 / 8888 tabular").signFont(.rowDistance)
    }
    .foregroundStyle(Color.ink)
    .padding()
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.surface)
}

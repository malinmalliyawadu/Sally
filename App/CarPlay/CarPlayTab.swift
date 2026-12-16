/// The CarPlay tab bar, in order. Today mirrors the phone's Today, Map puts Today on the
/// system's map under the phone's Map tab name, and Find is the phone's Search without typing,
/// sharing their symbols. Nothing else names the tabs, so narrowing CarPlay to fuel only, if
/// Apple asks, is a change here.
enum CarPlayTab: String, CaseIterable {
    case today
    case map
    case saved
    case find

    var title: String {
        switch self {
        case .today: AppTab.today.title
        case .map: AppTab.map.title
        case .saved: "Saved"
        case .find: "Find"
        }
    }

    /// SF Symbol for the tab, the same as the phone's tab bar where there is one.
    var symbol: String {
        switch self {
        case .today: AppTab.today.symbol
        case .map: AppTab.map.symbol
        case .saved: "bookmark.fill"
        case .find: AppTab.search.symbol
        }
    }

    /// Which tabs go first when the car allows fewer: the answers and the day, then his own
    /// places, then finding, then the map, which shows again what the lists already say.
    static let priority: [CarPlayTab] = [.today, .saved, .find, .map]

    /// The tabs to show when the car allows at most `maximum`, in tab bar order. Apple
    /// allows four for this category today; the car decides at runtime.
    static func shown(maximum: Int) -> [CarPlayTab] {
        let kept = Set(priority.prefix(max(1, maximum)))
        return allCases.filter(kept.contains)
    }
}

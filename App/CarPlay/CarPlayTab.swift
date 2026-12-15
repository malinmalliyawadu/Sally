/// The CarPlay tab bar, in order. Mirrors the phone's tabs (`AppTab`) and shares their
/// symbols; Find is the phone's Search without typing. Nothing else names the tabs, so
/// narrowing CarPlay to fuel only, if Apple asks, is a change here.
enum CarPlayTab: String, CaseIterable {
    case now
    case discover
    case saved
    case find

    var title: String {
        switch self {
        case .now: AppTab.now.title
        case .discover: AppTab.discover.title
        case .saved: AppTab.saved.title
        case .find: "Find"
        }
    }

    /// SF Symbol for the tab, the same as the phone's tab bar.
    var symbol: String {
        switch self {
        case .now: AppTab.now.symbol
        case .discover: AppTab.discover.symbol
        case .saved: AppTab.saved.symbol
        case .find: AppTab.search.symbol
        }
    }

    /// Which tabs go first when the car allows fewer: the answers, then his own places,
    /// then finding, and Discover last, as the one that is nice rather than needed.
    static let priority: [CarPlayTab] = [.now, .saved, .find, .discover]

    /// The tabs to show when the car allows at most `maximum`, in tab bar order. Apple
    /// allows four for this category today; the car decides at runtime.
    static func shown(maximum: Int) -> [CarPlayTab] {
        let kept = Set(priority.prefix(max(1, maximum)))
        return allCases.filter(kept.contains)
    }
}

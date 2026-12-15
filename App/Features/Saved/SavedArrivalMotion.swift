import SwiftUI

/// The once-after-import moment on Your places, as view state: the lead panel settles, then
/// the nearest rows arrive in order, `Motion.arriveStagger` apart, in under a second. Scrolling
/// or opening a place ends it at once; Reduce Motion skips it.
struct Arrival: Equatable {
    private(set) var isPlaying = false
    private(set) var rowsReleased = true
    /// Rows past this many (after the panel) appear at once: the stagger is for the screen.
    static let staggeredRows = 8

    /// When the rows start, as the panel finishes settling.
    static let rowDelay = 0.3

    /// The whole moment: the last staggered row has landed.
    static let duration = rowDelay + Double(staggeredRows) * Motion.arriveStagger + 0.35

    mutating func prepare() {
        isPlaying = true
        rowsReleased = false
    }

    mutating func releaseRows() { rowsReleased = true }

    mutating func end() {
        isPlaying = false
        rowsReleased = true
    }
}

/// Holds a row back and lets it arrive in rank order while the arrival plays: a short lift
/// and fade. Ranks below `SavedView.leadCount` are the lead panel, which comes first.
struct ArrivalRow: ViewModifier {
    let rank: Int
    let arrival: Arrival

    func body(content: Content) -> some View {
        let isLead = rank < SavedView.leadCount
        let order = max(0, rank - SavedView.leadCount)
        let staggered = isLead || order < Arrival.staggeredRows
        let held = !arrival.rowsReleased && staggered
        let animation = isLead
            ? Motion.arriveLead
            : Motion.arriveRow.delay(Arrival.rowDelay + Double(order) * Motion.arriveStagger)
        content
            .opacity(held ? 0 : 1)
            .offset(y: held ? 16 : 0)
            .animation(arrival.isPlaying && staggered ? animation : nil, value: arrival.rowsReleased)
    }
}

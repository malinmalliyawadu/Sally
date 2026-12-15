import SallyCore
import SwiftUI

/// The detail screen for any place, wherever it was tapped. Every tab's navigation goes
/// through here, so a waterfall, a camp and a diesel station all open the same detail.
struct PlaceDestination: View {
    let place: Place

    var body: some View {
        PlaceDetailView(place: place)
    }
}

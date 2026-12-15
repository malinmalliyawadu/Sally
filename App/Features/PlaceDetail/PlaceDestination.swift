import SallyCore
import SwiftUI

/// The detail screen for any place, wherever it was tapped: things worth seeing open the
/// scenic Discover detail, everything else the services detail. Every tab's navigation
/// goes through here so a waterfall never lands on a screen built for a petrol station.
struct PlaceDestination: View {
    let place: Place

    var body: some View {
        if place.kind.isDiscovery {
            DiscoverDetailView(place: place)
        } else {
            PlaceDetailView(place: place)
        }
    }
}

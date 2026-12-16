import CarPlay
import MapKit
import SallyCore

/// Keeps one `CPPointOfInterestTemplate` showing a `CarPlayMap`: the system's map with
/// Sally's pins on it and a Directions button on each.
///
/// The template frames the map on its pins whenever they are set, so they are set as seldom
/// as will do: at once when different places come in, but when only the words change (the
/// distances as the van rolls on, "open until"), at most once a minute. The chosen pin stays
/// chosen across updates.
@MainActor
final class CarPlayMapRenderer: NSObject, CPPointOfInterestTemplateDelegate {
    let template: CPPointOfInterestTemplate
    /// Runs when Malin moves the map, and when the template frames new pins.
    var mapDidMove: ((CarPlayMapRegion) -> Void)?

    /// Least time between two updates that change only words.
    static let wordsInterval: Duration = .seconds(60)

    private let pinArtwork: CarPlayArtworkRenderer
    private let selectedArtwork: CarPlayArtworkRenderer
    private let perform: (CarPlayAction) -> Void
    private var content: CarPlayMap?
    private var selectedID: String?
    private var lastSet: ContinuousClock.Instant?

    /// The pins on the map now.
    var pins: [CarPlayPin] { content?.pins ?? [] }

    /// - Parameter perform: runs a pin's Directions.
    init(scale: CGFloat, perform: @escaping (CarPlayAction) -> Void) {
        template = CPPointOfInterestTemplate(title: "", pointsOfInterest: [], selectedIndex: NSNotFound)
        pinArtwork = CarPlayArtworkRenderer(size: CPPointOfInterest.pinImageSize, scale: scale, use: .pin)
        selectedArtwork = CarPlayArtworkRenderer(size: CPPointOfInterest.selectedPinImageSize, scale: scale, use: .pin)
        self.perform = perform
        super.init()
        template.pointOfInterestDelegate = self
    }

    func show(_ next: CarPlayMap) {
        if template.title != next.title { template.title = next.title }
        defer { content?.title = next.title }

        let shown = content?.pins ?? []
        guard next.pins != shown || content == nil else { return }
        let samePlaces = next.pins.map(\.id) == shown.map(\.id)
        if samePlaces, let lastSet, ContinuousClock.now - lastSet < Self.wordsInterval { return }

        content = next
        lastSet = .now
        let selected = selectedID.flatMap { id in next.pins.firstIndex { $0.id == id } }
        if selected == nil { selectedID = nil }
        template.setPointsOfInterest(next.pins.map(pointOfInterest), selectedIndex: selected ?? NSNotFound)
    }

    // MARK: Building

    private func pointOfInterest(_ pin: CarPlayPin) -> CPPointOfInterest {
        let location = MKMapItem(
            location: CLLocation(latitude: pin.coordinate.lat, longitude: pin.coordinate.lon), address: nil
        )
        location.name = pin.title
        let poi = CPPointOfInterest(
            location: location, title: pin.title, subtitle: pin.subtitle, summary: pin.summary,
            detailTitle: nil, detailSubtitle: nil, detailSummary: nil,
            pinImage: pinArtwork.image(for: pin.artwork),
            selectedPinImage: selectedArtwork.image(for: pin.selectedArtwork)
        )
        if let destination = pin.destination {
            poi.primaryButton = CPTextButton(title: CarPlayDetails.directionsTitle, textStyle: .confirm) { [perform] _ in
                perform(.go(destination))
            }
        }
        poi.userInfo = pin.id
        return poi
    }

    // MARK: CPPointOfInterestTemplateDelegate

    // CarPlay calls these on its connection's queue, not the main thread, whatever the SDK's
    // annotation says (seen on iOS 27.3: the isolation check trapped). So they take what they
    // need there and hop to the main actor, in order.

    nonisolated func pointOfInterestTemplate(_ template: CPPointOfInterestTemplate, didChangeMapRegion region: MKCoordinateRegion) {
        let moved = CarPlayMapRegion(
            center: Coordinate(lat: region.center.latitude, lon: region.center.longitude),
            latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta
        )
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.mapDidMove?(moved) }
        }
    }

    nonisolated func pointOfInterestTemplate(
        _ template: CPPointOfInterestTemplate, didSelectPointOfInterest pointOfInterest: CPPointOfInterest
    ) {
        let id = pointOfInterest.userInfo as? String
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.selectedID = id }
        }
    }
}

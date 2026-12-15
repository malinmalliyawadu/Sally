import SallyCore
import SwiftUI

/// The top of the wall: the whole country in the light over Sally now, his trail across it as
/// a paper line with a lamp at every stay, and the nights in Sally lettered on the sea.
struct TripHead: View {
    let stays: [TripLog.Stay]
    let trail: [Coordinate]
    let nightCount: Int
    let now: Date
    let width: CGFloat
    let height: CGFloat
    let topInset: CGFloat

    @State private var controller = LandMapController(spanKilometres: 1500)

    var body: some View {
        ZStack(alignment: .topLeading) {
            LandMap(controller) { projection in
                TrailDrawing(projection: projection, trail: trail, stays: stays)
            }
            .frame(width: width, height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            lettering
                .frame(width: (width * 0.5).rounded(), alignment: .leading)
                .padding(.leading, Space.screen)
                // Under the status bar, beside the bar's one button.
                .padding(.top, max(topInset - 44, 56))
        }
        .frame(width: width, height: height)
        .clipped()
        .onAppear(perform: frame)
        .onChange(of: FrameKey(width: width, height: height, topInset: topInset)) { frame() }
    }

    /// The nights in Sally, set on the Tasman Sea: the figure huge, the words under it.
    private var lettering: some View {
        let column = (width * 0.5).rounded() - Space.screen
        return VStack(alignment: .leading, spacing: Space.xs) {
            if nightCount == 0 {
                PosterTitle("Your trip", width: column, maxSize: 72)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    let figure = nightCount.formatted()
                    PosterTitle(figure, width: column, maxSize: 150, maxLines: 1)
                        // Optical alignment: the numerals' side bearing grows with the size.
                        .offset(x: -PosterFit.fit(figure, width: column, maxSize: 150, maxLines: 1).size * 0.035)
                    PosterTitle(nightCount == 1 ? "night in Sally" : "nights in Sally", width: column, maxSize: 44)
                }
            }
        }
        .foregroundStyle(Color.paper)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(nightCount == 0 ? "Your trip" : "\(TripText.nightsWord(nightCount)) in Sally"))
        .accessibilityAddTraits(.isHeader)
        .artTypeLimit()
    }

    private struct FrameKey: Equatable {
        let width: CGFloat
        let height: CGFloat
        let topInset: CGFloat
    }

    /// The whole country, always in the same place, so the lettering always sits on the sea.
    /// The southern point sits past South Cape so Stewart Island's coast clears the edge.
    private static let newZealand = [
        Coordinate(lat: -34.39, lon: 172.68), Coordinate(lat: -37.52, lon: 178.55),
        Coordinate(lat: -47.75, lon: 167.6), Coordinate(lat: -45.75, lon: 166.42),
    ]

    private func frame() {
        controller.light = LandLight(at: stays.first?.coordinate ?? Coordinate(lat: -41.29, lon: 174.78), date: now)
        controller.showsRoads = false
        controller.fit(Self.newZealand, padding: EdgeInsets(top: topInset * 0.8, leading: Space.xs, bottom: 56, trailing: Space.xs),
                       animated: false)
    }
}

/// His trail as a paper line over the land, with a lamp at each stay. Tonight's lamp is lit
/// bigger.
private struct TrailDrawing: View {
    let projection: LandMapProjection
    let trail: [Coordinate]
    let stays: [TripLog.Stay]

    var body: some View {
        let points = trail.compactMap(projection.point(for:))
        ZStack(alignment: .topLeading) {
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(Color.keyInk, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(Color.paper, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            ForEach(stays.reversed()) { stay in
                if let point = projection.point(for: stay.coordinate) {
                    let size: CGFloat = stay.isTonight ? 17 : 11
                    Circle()
                        .fill(Color.sunlight)
                        .stroke(Color.keyInk, lineWidth: stay.isTonight ? 3 : 2.5)
                        .frame(width: size, height: size)
                        .position(point)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

import CoreGraphics
import Foundation
import SallyCore
import SwiftUI

extension TripLog.Stay {
    /// What the stay's poster is of. Keyed on the spot, so a stay moved to another camp gets
    /// new art, and two stays at the same camp share theirs.
    var posterSubject: PosterSubject {
        let key = String(format: "stay%.4f_%.4f", coordinate.lat, coordinate.lon)
        return PosterSubject(id: key, name: name, coordinate: coordinate)
    }

    /// The light of the evening he got there. An arrival in daylight is drawn half an hour
    /// before sunset, the evening he spent there; one after that, in the light he arrived in.
    var light: LandLight {
        var moment = arrival
        if let sun = Sun.times(on: arrival, at: coordinate) {
            let evening = sun.sunset.addingTimeInterval(-30 * 60)
            if arrival >= sun.sunrise, arrival < evening { moment = evening }
        }
        return LandLight(at: coordinate, date: moment)
    }
}

/// One poster on the wall, with Sally parked in it: a flat sky in the poster's own inks at
/// once, then the art with a short fade when it has been drawn. Lets go of its image when it scrolls away, so a long
/// trip never holds every poster in memory.
struct StayArtwork: View {
    let subject: PosterSubject
    let light: LandLight
    let size: CGSize

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: CGImage?

    /// Where the skyline sits on wall posters (fixed by `LandSnapshot.image`).
    static let horizon: CGFloat = 0.4

    var body: some View {
        ZStack {
            StaySky(light: light, horizon: Self.horizon)
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .task(id: key) { await load() }
        .onDisappear { image = nil }
        .accessibilityHidden(true)
    }

    private var key: PosterRequest {
        PosterRequest(subject: subject, light: light, size: CGSize(width: size.width.rounded(), height: size.height.rounded()),
                      scale: displayScale)
    }

    private func load() async {
        let request = key
        if let hit = PosterShelf.shared.image(for: request) {
            image = hit
            return
        }
        guard let drawn = await PosterLine.shared.draw(request), !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.25)) { image = drawn }
    }
}

/// The flat sky and land a poster is printed in, shown while its art is drawn.
struct StaySky: View {
    let light: LandLight
    let horizon: CGFloat

    var body: some View {
        GeometryReader { geo in
            let inks = light.inks
            let h = geo.size.height * horizon
            VStack(spacing: 0) {
                Rectangle().fill(inks.sky[0].color).frame(height: h * CGFloat(LandInks.skyBandEdges.x))
                Rectangle().fill(inks.sky[1].color).frame(height: h * CGFloat(LandInks.skyBandEdges.y - LandInks.skyBandEdges.x))
                Rectangle().fill(inks.sky[2].color).frame(height: h * CGFloat(1 - LandInks.skyBandEdges.y))
                Rectangle().fill(inks.foreground.color)
            }
        }
    }
}

/// A poster for the wall, as `LandSnapshot.image` draws it.
nonisolated struct PosterRequest: Hashable, Sendable {
    let subject: PosterSubject
    let light: LandLight
    let size: CGSize
    let scale: CGFloat

    var cacheKey: String {
        "\(subject.id)|\(light.mood.rawValue)|\(Int(light.sunAzimuth / 10))|\(Int(light.sunAltitude / 4))|\(Int(size.width))x\(Int(size.height))@\(Int(scale))"
    }
}

/// The wall's posters that were drawn lately, so scrolling back shows them at once. Lets go
/// under memory pressure.
nonisolated final class PosterShelf: @unchecked Sendable {
    static let shared = PosterShelf()
    private let cache = NSCache<NSString, CGImageBox>()

    private init() {
        cache.countLimit = 24
    }

    func image(for request: PosterRequest) -> CGImage? {
        cache.object(forKey: request.cacheKey as NSString)?.image
    }

    func store(_ image: CGImage, for request: PosterRequest) {
        cache.setObject(CGImageBox(image), forKey: request.cacheKey as NSString)
    }

    private final class CGImageBox {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }
}

/// Draws wall posters one at a time, newest request first: the posters on screen now come
/// before ones that were asked for while scrolling past. A request whose poster has left the
/// screen (its task cancelled) is dropped before it costs a render.
actor PosterLine {
    static let shared = PosterLine()

    private var busy = false
    private var waiting: [(id: UUID, turn: CheckedContinuation<Bool, Never>)] = []

    func draw(_ request: PosterRequest) async -> CGImage? {
        guard await takeTurn() else { return nil }
        defer { passTurn() }
        guard !Task.isCancelled else { return nil }
        guard let image = await LandSnapshot.image(subject: request.subject, light: request.light,
                                                   size: request.size, scale: request.scale, van: 1) else { return nil }
        PosterShelf.shared.store(image, for: request)
        return image
    }

    private func takeTurn() async -> Bool {
        if !busy {
            busy = true
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.leave(id) }
        }
    }

    private func leave(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).turn.resume(returning: false)
    }

    private func passTurn() {
        if let next = waiting.popLast() {
            next.turn.resume(returning: true)
        } else {
            busy = false
        }
    }
}

import SwiftUI

/// The art. Fills its space, edge to edge.
///
/// - `horizon`: where the skyline sits, as a fraction of the height from the top (Today wants
///   about 0.45, cards about 0.4). Titles keep their contrast down to
///   `LandLight.titleZoneBottom(horizon:)`.
/// - `rises`: play "the light comes up" once: the land and sky are printed over the earlier
///   light from the horizon up while the sun climbs to its place. Not under Reduce Motion.
/// - `shift`: -1...1 pager parallax. Moves the layers (sky least, plants most); never redraws.
///   Ignored under Reduce Motion.
/// - `floor`: where the interface panel begins, as a fraction of the height (Today passes about
///   0.6). Below 1, a near hill with a pale road rises just above it, and the composer keeps the
///   interest above it.
/// - `van`: nil for no van; 0...1 is Sally driving in along the road from the left edge, 1 is
///   parked. Animates smoothly when SwiftUI animates it.
/// - `tilts`: turning the phone moves the eye a little, and every pixel of the land moves by
///   its own distance (see `LandDepth`, `PosterTilt`). Not under Reduce Motion.
struct LandPoster: View {
    let subject: PosterSubject
    let light: LandLight
    let horizon: CGFloat
    let rises: Bool
    let shift: CGFloat
    let floor: CGFloat
    let van: Double?
    let tilts: Bool

    init(_ subject: PosterSubject, light: LandLight, horizon: CGFloat = 0.5, rises: Bool = false, shift: CGFloat = 0,
         floor: CGFloat = 1, van: Double? = nil, tilts: Bool = true) {
        self.subject = subject
        self.light = light
        self.horizon = horizon
        self.rises = rises
        self.shift = shift
        self.floor = floor
        self.van = van
        self.tilts = tilts
    }

    /// Extra width on each side, as a fraction of the width, so parallax never shows an edge.
    static let overscan: CGFloat = 0.06

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var art: LandArt?
    @State private var before: LandArt?
    /// 0 shows the earlier light, 1 the light now.
    @State private var progress: CGFloat = 1
    @State private var hasRisen = false
    @State private var isOnScreen = false
    @State private var isWatchingTilt = false

    private var hill: Bool { floor < 1 || van != nil }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                placeholder(size)
                if let art, fits(art, size) {
                    if let before, progress < 1 {
                        layers(before, size: size, discRise: 0)
                        layers(art, size: size, discRise: 1 - progress)
                            .mask(alignment: .bottom) {
                                Rectangle().frame(height: size.height * progress)
                            }
                    } else {
                        layers(art, size: size, discRise: 0)
                            .transition(.opacity)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .task(id: TaskKey(subject: subject, light: light, size: size, horizon: horizon, scale: displayScale,
                              floor: floor, hill: hill)) {
                await load(size: size)
            }
        }
        .onAppear { isOnScreen = true; watchTilt() }
        .onDisappear { isOnScreen = false; watchTilt() }
        .onChange(of: reduceMotion) { watchTilt() }
        .accessibilityElement()
        .accessibilityLabel(Text(subject.name))
        .accessibilityAddTraits(.isImage)
    }

    private struct TaskKey: Hashable {
        let subject: PosterSubject
        let light: LandLight
        let size: CGSize
        let horizon: CGFloat
        let scale: CGFloat
        let floor: CGFloat
        let hill: Bool
    }

    /// Flat sky over the foreground ink while the art is drawn: already the poster's colours.
    private func placeholder(_ size: CGSize) -> some View {
        let inks = LandSnapshot.inks(subject: subject, light: light)
        return VStack(spacing: 0) {
            Rectangle().fill(inks.sky[0].color).frame(height: size.height * horizon * CGFloat(LandInks.skyBandEdges.x))
            Rectangle().fill(inks.sky[1].color).frame(height: size.height * horizon * CGFloat(LandInks.skyBandEdges.y - LandInks.skyBandEdges.x))
            Rectangle().fill(inks.sky[2].color).frame(height: size.height * horizon * CGFloat(1 - LandInks.skyBandEdges.y))
            Rectangle().fill(inks.foreground.color)
        }
        .frame(width: size.width, height: size.height)
    }

    private func layers(_ art: LandArt, size: CGSize, discRise: CGFloat) -> some View {
        LandLayers(art: art, size: size, discRise: discRise, horizon: horizon, floor: floor, hill: hill, van: van,
                   shift: reduceMotion ? 0 : max(-1, min(1, shift)), tilts: tilts && !reduceMotion)
    }

    /// Art painted for another shape (a sheet still opening, say) would show stretched: the
    /// flat bands stand in until the right one is ready.
    private func fits(_ art: LandArt, _ size: CGSize) -> Bool {
        guard art.size.height > 0, size.height > 0 else { return false }
        let wanted = size.width * (1 + 2 * Self.overscan) / size.height
        return abs(art.size.width / art.size.height / wanted - 1) < 0.02
    }

    /// Keeps the gyro running while this poster is on screen and tilts.
    private func watchTilt() {
        let wanted = isOnScreen && tilts && !reduceMotion
        guard wanted != isWatchingTilt else { return }
        isWatchingTilt = wanted
        if wanted { PosterTilt.shared.startWatching() } else { PosterTilt.shared.stopWatching() }
    }

    private func load(size: CGSize) async {
        // Sizes pass through quickly while a sheet opens: only paint for one that stays.
        try? await Task.sleep(for: .milliseconds(30))
        guard !Task.isCancelled else { return }
        let scale = displayScale
        guard let next = await LandSnapshot.art(subject: subject, light: light, size: size, scale: scale,
                                                horizon: horizon, overscan: Self.overscan, floor: floor, hill: hill),
              !Task.isCancelled else { return }
        if rises, !hasRisen, !reduceMotion {
            hasRisen = true
            let earlier = LandLight(mood: light.earlierMood, sunAzimuth: light.sunAzimuth, sunAltitude: light.sunAltitude - 8, moon: light.moon)
            if earlier.mood != light.mood,
               let b = await LandSnapshot.art(subject: subject, light: light, paintedIn: earlier, size: size, scale: scale,
                                              horizon: horizon, overscan: Self.overscan, floor: floor, hill: hill) {
                before = b
                progress = 0
                art = next
                withAnimation(.timingCurve(0.25, 0.1, 0.25, 1, duration: 1.2)) { progress = 1 }
                return
            }
        }
        if art == nil {
            withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.3)) { art = next }
        } else {
            art = next
        }
    }
}

/// The art's layers, each moved by the pager's shift and the eye's tilt. Only the pieces that
/// move (`TiltOffset`, `LandTiltedLand`) read the eye, so a tilt redraws nothing else.
private struct LandLayers: View {
    let art: LandArt
    let size: CGSize
    let discRise: CGFloat
    let horizon: CGFloat
    let floor: CGFloat
    let hill: Bool
    let van: Double?
    let shift: CGFloat
    let tilts: Bool

    var body: some View {
        let full = size.width * (1 + 2 * LandPoster.overscan)
        let base = -size.width * LandPoster.overscan
        let s = shift
        let travel = size.width * LandPoster.overscan
        let lift = discRise * (art.disc.map { max(0, size.height * horizon - $0.center.y * size.height + $0.radius * full * 1.2) } ?? 0)
        return ZStack(alignment: .topLeading) {
            Image(decorative: art.sky, scale: 1)
                .resizable()
                .frame(width: full, height: size.height)
                .offset(x: base - s * travel * 0.25)
                .modifier(TiltOffset(nearness: 0, tilts: tilts))
            if let disc = art.disc, let shadow = disc.shadow {
                Circle()
                    .fill(shadow.color)
                    .frame(width: disc.radius * 2 * full, height: disc.radius * 2 * full)
                    .position(x: disc.center.x * full, y: disc.center.y * size.height)
                    .frame(width: full, height: size.height, alignment: .topLeading)
                    .offset(x: base - s * travel * 0.45, y: lift)
                    .modifier(TiltOffset(nearness: 0, tilts: tilts))
            }
            if let disc = art.disc {
                LandDiscShape(disc: disc)
                    .fill(disc.ink.color)
                    .frame(width: full, height: size.height)
                    .offset(x: base - s * travel * 0.45, y: lift)
                    .modifier(TiltOffset(nearness: 0, tilts: tilts))
            }
            land(width: full)
                .offset(x: base - s * travel)
            if let scenery = art.scenery {
                let layout = LandSceneryCache.layout(scenery, size: size, horizon: art.horizon, floor: floor, hill: hill, van: van != nil)
                LandNearLayer(layout: layout, scenery: scenery, progress: van ?? 0, showsVan: van != nil, size: size)
                    .offset(x: -s * travel * 1.25)
                    .modifier(TiltOffset(nearness: LandDepth.nearLayer, tilts: tilts))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// The land, each pixel moved by its own nearness when it tilts.
    @ViewBuilder
    private func land(width: CGFloat) -> some View {
        if tilts, let depth = art.depth {
            LandTiltedLand(land: art.land, depth: depth)
                .frame(width: width, height: size.height)
        } else {
            Image(decorative: art.land, scale: 1)
                .resizable()
                .frame(width: width, height: size.height)
        }
    }
}

/// Moves a layer at `nearness` with the eye (see `LandDepth.offset`).
private struct TiltOffset: ViewModifier {
    let nearness: CGFloat
    let tilts: Bool

    func body(content: Content) -> some View {
        let o = tilts ? LandDepth.offset(nearness: nearness, eye: PosterTilt.shared.eye) : .zero
        content.offset(x: o.width, y: o.height)
    }
}

/// The near layer: the hill and road, Sally on the road, and the plants in front of her.
/// Only Sally's place animates; the shapes are laid out once per size.
private struct LandNearLayer: View, Animatable {
    let layout: LandScenery.Layout
    let scenery: LandScenery
    var progress: Double
    let showsVan: Bool
    let size: CGSize
    /// Drawn this far past each side edge (the shapes run on to 15% past it), so moving the
    /// layer with the pager or the tilt never shows its edge.
    var bleed: CGFloat { size.width * 0.15 }

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                ctx.translateBy(x: bleed, y: 0)
                if let hill = layout.hill { ctx.fill(Path(hill), with: .color(Ink(scenery.hillInk).color)) }
                if let rim = layout.hillLit { ctx.fill(Path(rim), with: .color(Ink(scenery.hillLit).color)) }
                if let road = layout.road { ctx.fill(Path(road), with: .color(Ink(scenery.roadInk).color)) }
            }
            .frame(width: size.width + 2 * bleed, height: size.height)
            .frame(width: size.width, height: size.height, alignment: .leading)
            .offset(x: -bleed)
            if showsVan, let place = LandScenery.vanPlacement(progress: CGFloat(progress), layout: layout, size: size) {
                let w = size.width * LandScenery.vanWidth
                let h = w / LandScenery.vanAspect
                let lights = scenery.vanLit ? LandScenery.vanLights(width: w) : nil
                if let lights {
                    vanLightCanvas(lights.beam, ink: scenery.beamInk, at: place)
                }
                SprinterMark(width: w)
                    .frame(width: w, height: h)
                    .rotationEffect(.radians(Double(place.angle)), anchor: UnitPoint(x: 0.5, y: LandScenery.vanWheelLine))
                    .position(x: place.point.x, y: place.point.y + h * (0.5 - LandScenery.vanWheelLine))
                if let lights {
                    vanLightCanvas(lights.windows, ink: LandScenery.lampInk, at: place)
                }
            }
            Canvas { ctx, _ in
                ctx.translateBy(x: bleed, y: 0)
                ctx.fill(Path(layout.plants), with: .color(Ink(scenery.plantInk).color))
                ctx.fill(Path(layout.plantsLit), with: .color(Ink(scenery.plantLit).color))
                ctx.fill(Path(layout.flowers), with: .color(Ink(scenery.flowerInk).color))
            }
            .frame(width: size.width + 2 * bleed, height: size.height)
            .frame(width: size.width, height: size.height, alignment: .leading)
            .offset(x: -bleed)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    /// A shape in Sally's own frame (see `LandScenery.vanLights`), placed where she is.
    private func vanLightCanvas(_ path: CGPath, ink: UInt32, at place: (point: CGPoint, angle: CGFloat)) -> some View {
        Canvas { ctx, _ in
            ctx.translateBy(x: place.point.x, y: place.point.y)
            ctx.rotate(by: .radians(Double(place.angle)))
            ctx.fill(Path(path), with: .color(Ink(ink).color))
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Plant shapes are a few thousand points: lay them out once per poster and size.
private enum LandSceneryCache {
    private struct Key: Hashable {
        let scenery: LandScenery
        let size: CGSize
        let horizon: CGFloat
        let floor: CGFloat
        let hill: Bool
        let van: Bool
    }

    private static let cache = OSLockedValue<[Key: LandScenery.Layout]>([:])

    static func layout(_ s: LandScenery, size: CGSize, horizon: CGFloat, floor: CGFloat, hill: Bool, van: Bool) -> LandScenery.Layout {
        let key = Key(scenery: s, size: size, horizon: horizon, floor: floor, hill: hill, van: van)
        if let hit = cache.withLock({ $0[key] }) { return hit }
        let l = s.layout(size: size, horizon: horizon, floor: floor, hill: hill, van: van)
        cache.withLock {
            if $0.count > 24 { $0.removeAll() }
            $0[key] = l
        }
        return l
    }
}

/// The sun, or the lit part of the moon, in a frame the size of the art.
nonisolated struct LandDiscShape: Shape {
    let disc: LandArt.Disc

    func path(in rect: CGRect) -> Path {
        Path(LandArt.discPath(disc, in: rect.size))
    }
}

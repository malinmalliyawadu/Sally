import SallyCore
import SwiftUI

extension View {
    /// DEBUG builds: `-sallyLandLab` launch arguments open the land lab over the app. Release
    /// builds: nothing.
    ///
    /// - `-sallyLandLab poster <lat>,<lon> <mood> [horizon]`: one full-screen poster with a
    ///   sample title in the light's title ink.
    /// - `-sallyLandLab rise <lat>,<lon> <mood>`: the same, playing "the light comes up".
    /// - `-sallyLandLab map <lat>,<lon> <span km> [mood] [pitch] [bearing]`: the map with
    ///   sample markers and a trail.
    /// - `-sallyLandLab sheet <mood>`: a contact sheet of poster cards.
    func landLab() -> some View {
        #if DEBUG
        modifier(LandLabModifier())
        #else
        self
        #endif
    }
}

#if DEBUG
private struct LandLabModifier: ViewModifier {
    private let args: [String]? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-sallyLandLab") else { return nil }
        return Array(a[(i + 1)...].prefix { !$0.hasPrefix("-sally") })
    }()

    func body(content: Content) -> some View {
        if let args {
            content.overlay { LandLab(args: args).ignoresSafeArea() }
        } else {
            content
        }
    }
}

private struct LandLab: View {
    let args: [String]

    private var mode: String { args.first ?? "poster" }
    private var coordinate: Coordinate {
        guard args.count > 1 else { return Coordinate(lat: -38.6857, lon: 176.0702) }
        let p = args[1].split(separator: ",").compactMap { Double($0) }
        return p.count == 2 ? Coordinate(lat: p[0], lon: p[1]) : Coordinate(lat: -38.6857, lon: 176.0702)
    }
    private func mood(at i: Int) -> LandLight.Mood { args.count > i ? LandLight.Mood(rawValue: args[i]) ?? .golden : .golden }

    var body: some View {
        switch mode {
        case "map": mapLab
        case "sheet": sheet
        default: posterLab(rises: mode == "rise")
        }
    }

    @State private var vanProgress = 0.0

    /// `poster <lat>,<lon> <mood> [horizon] [floor] [van: none|parked|drive] [name]`
    private func posterLab(rises: Bool) -> some View {
        let light = LandLight.typical(mood(at: 2))
        let horizon = args.count > 3 ? CGFloat(Double(args[3]) ?? 0.45) : 0.45
        let floor = args.count > 4 ? CGFloat(Double(args[4]) ?? 1) : 1
        let vanMode = args.count > 5 ? args[5] : "none"
        let name = args.count > 6 ? args[6] : "Ruapehu"
        let subject = PosterSubject(id: "lab:\(name)", name: name, coordinate: coordinate)
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                LandPoster(subject, light: light, horizon: horizon, rises: rises, floor: floor,
                           van: vanMode == "none" ? nil : (vanMode == "parked" ? 1 : vanProgress))
                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                        .font(.custom("Gabarito", size: 60).weight(.black))
                        .foregroundStyle(light.titleInk)
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                    Text("A day on the mountain, 1 h 20 away")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(light.secondaryInk)
                }
                .padding(.horizontal, 24)
                .padding(.top, geo.safeAreaInsets.top + 40)
                if floor < 1 {
                    UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                        .fill(Color(red: 1, green: 0.965, blue: 0.886))
                        .frame(height: geo.size.height * (1 - floor) + geo.safeAreaInsets.bottom)
                        .offset(y: geo.size.height * floor)
                }
            }
        }
        .preferredColorScheme(light.isDark ? .dark : .light)
        .task {
            guard vanMode == "drive" else { return }
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 2.4)) { vanProgress = 1 }
        }
    }

    @State private var controller = LandMapController()

    private var mapLab: some View {
        let span = args.count > 2 ? Double(args[2]) ?? 60 : 60
        let light = LandLight.typical(mood(at: 3))
        let pitch = args.count > 4 ? Double(args[4]) ?? 0 : 0
        let bearing = args.count > 5 ? Double(args[5]) ?? 0 : 0
        let marks = [Coordinate(lat: -45.0312, lon: 168.6626), Coordinate(lat: -38.6857, lon: 176.0702),
                     Coordinate(lat: -39.2812, lon: 175.5685), Coordinate(lat: -41.2865, lon: 174.7762)]
        return LandMap(controller) { projection in
            ForEach(marks.indices, id: \.self) { i in
                if let p = projection.point(for: marks[i]) {
                    Circle().fill(Color(red: 0.83, green: 0.26, blue: 0.12))
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .frame(width: 16, height: 16)
                        .position(p)
                        .accessibilityLabel(Text("Marker \(i + 1)"))
                }
            }
        }
        .onAppear {
            controller.light = light
            controller.trail = [Coordinate(lat: -34.43, lon: 172.68), Coordinate(lat: -36.85, lon: 174.76),
                                Coordinate(lat: -38.69, lon: 176.07), Coordinate(lat: -39.28, lon: 175.57),
                                Coordinate(lat: -41.29, lon: 174.78), Coordinate(lat: -43.53, lon: 172.64),
                                Coordinate(lat: -45.03, lon: 168.66), Coordinate(lat: -46.41, lon: 168.35)]
            controller.fly(to: coordinate, spanKilometres: span, animated: false)
            if pitch > 0 || bearing != 0 {
                controller.beginGesture()
                controller.tilt(by: -pitch / 0.35, began: false)
                controller.endGesture()
                if bearing != 0 {
                    controller.pinchRotate(at: CGPoint(x: 200, y: 430), scale: 1, rotation: -bearing * .pi / 180, began: true)
                    controller.endGesture()
                }
            }
        }
    }

    private static let sheetPlaces: [(String, Double, Double)] = [
        ("Taupō", -38.6857, 176.0702), ("Queenstown", -45.0312, 168.6626), ("Milford Sound", -44.6414, 167.8974),
        ("Aoraki", -43.7350, 170.0960), ("New Plymouth", -39.0556, 174.0752), ("Wānaka", -44.7031, 169.1321),
        ("Kaikōura", -42.4008, 173.6814), ("Auckland", -36.8485, 174.7633), ("Invercargill", -46.4132, 168.3538),
        ("Castlepoint", -40.9017, 176.2263), ("Lake Tekapo", -44.0047, 170.4772), ("Whakapapa", -39.2006, 175.5417),
    ]

    private var sheet: some View {
        let light = LandLight.typical(mood(at: 1))
        return ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Self.sheetPlaces, id: \.0) { p in
                    LandPoster(PosterSubject(id: "lab:\(p.0)", name: p.0, coordinate: Coordinate(lat: p.1, lon: p.2)),
                               light: light, horizon: 0.4)
                        .aspectRatio(0.72, contentMode: .fit)
                        .overlay(alignment: .topLeading) {
                            Text(p.0).font(.headline.weight(.heavy)).foregroundStyle(light.titleInk).padding(10)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 60)
        }
        .background(Color(red: 0.08, green: 0.23, blue: 0.31))
    }
}
#endif

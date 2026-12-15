import Foundation

// MARK: - Landmass

/// Which piece of New Zealand a coordinate is on, so a straight-line distance is never read as
/// a drive across Cook Strait or Foveaux Strait. Coarse by design: hand-drawn lines through the
/// straits and boxes around the islands a van cannot drive to (a ferry is not a drive).
public enum Landmass: String, CaseIterable, Sendable {
    case northIsland
    case southIsland
    case stewartIsland
    case waiheke
    case greatBarrier
    case rangitoto
    case kawau
    case kapiti
    case chathams
    /// One of the smaller islands reached by boat: Tiritiri Matangi, Mana, Matiu/Somes, Quail
    /// Island, Whakaari, Tūhua, Hauturu.
    case offshoreIsland

    /// True for the two islands Sally's drive estimates are made for.
    public var isMainIsland: Bool { self == .northIsland || self == .southIsland }

    /// The landmass under a coordinate.
    public static func of(_ c: Coordinate) -> Landmass {
        let lat = c.lat, lon = c.lon
        if lon < -170 || lon > 182 { return .chathams }
        for (land, box) in islandBoxes where box.contains(lat: lat, lon: lon) { return land }
        if lat < -46.65 && lon < 168.6 { return .stewartIsland }
        return isEastOfCookStrait(lat: lat, lon: lon) ? .northIsland : .southIsland
    }

    /// True when a van can drive from one to the other.
    public static func canDrive(from a: Coordinate, to b: Coordinate) -> Bool {
        of(a) == of(b)
    }

    private struct Box {
        let south: Double, north: Double, west: Double, east: Double
        func contains(lat: Double, lon: Double) -> Bool {
            lat >= south && lat <= north && lon >= west && lon <= east
        }
    }

    private static let islandBoxes: [(Landmass, Box)] = [
        (.waiheke, Box(south: -36.87, north: -36.74, west: 174.92, east: 175.17)),
        (.greatBarrier, Box(south: -36.36, north: -35.98, west: 175.25, east: 175.56)),
        (.rangitoto, Box(south: -36.812, north: -36.75, west: 174.815, east: 174.92)),
        (.kawau, Box(south: -36.46, north: -36.38, west: 174.79, east: 174.89)),
        (.kapiti, Box(south: -40.89, north: -40.82, west: 174.88, east: 174.95)),
        (.offshoreIsland, Box(south: -36.635, north: -36.595, west: 174.87, east: 174.91)),  // Tiritiri Matangi
        (.offshoreIsland, Box(south: -41.10, north: -41.075, west: 174.765, east: 174.795)),  // Mana
        (.offshoreIsland, Box(south: -41.265, north: -41.25, west: 174.857, east: 174.872)),  // Matiu/Somes
        (.offshoreIsland, Box(south: -43.64, north: -43.622, west: 172.675, east: 172.70)),  // Quail Island
        (.offshoreIsland, Box(south: -37.54, north: -37.50, west: 177.15, east: 177.21)),  // Whakaari
        (.offshoreIsland, Box(south: -37.31, north: -37.26, west: 176.22, east: 176.28)),  // Tūhua
        (.offshoreIsland, Box(south: -36.23, north: -36.17, west: 175.04, east: 175.12)),  // Hauturu
        (.offshoreIsland, Box(south: -46.66, north: -46.645, west: 168.40, east: 168.42)),  // Dog Island
        (.offshoreIsland, Box(south: -46.945, north: -46.925, west: 168.112, east: 168.145)),  // Ulva Island
    ]

    /// A line through Cook Strait from west of Farewell Spit, between the Marlborough Sounds
    /// and the Wellington coast, out past Cape Palliser. North of its first point is all North
    /// Island; south of its last point is all South Island.
    private static let strait: [(lat: Double, lon: Double)] = [
        (-39.90, 172.50), (-40.50, 174.00), (-41.15, 174.50), (-41.60, 174.62), (-42.60, 176.50),
    ]

    private static func isEastOfCookStrait(lat: Double, lon: Double) -> Bool {
        guard let first = strait.first, let last = strait.last else { return true }
        if lat >= first.lat { return true }
        if lat <= last.lat { return false }
        for (a, b) in zip(strait, strait.dropFirst()) where lat <= a.lat && lat >= b.lat {
            let t = (a.lat - lat) / (a.lat - b.lat)
            return lon > a.lon + t * (b.lon - a.lon)
        }
        return true
    }
}

// MARK: - Drive areas

/// Parts of a main island that a straight line misreads badly, each joined to the rest only
/// through a few passes or towns ("gateways"): the West Coast behind the Southern Alps (Franz
/// Josef is 35 km from Aoraki Mount Cook Village and some 6 hours by road), the Aoraki valley
/// behind Pukaki, Milford Sound and the Hollyford behind Te Anau, and the Coromandel Peninsula
/// behind the Firth of Thames. Fiordland west of Lakes Te Anau and Manapouri (Doubtful Sound,
/// the West Arm) has no road in at all.
///
/// Harbours, sounds and ranges that a straight line crosses, each added only where the line
/// is under about 60 percent of the drive: the south Wairarapa coast behind the Remutaka
/// range (Corner Creek, Lake Ferry, the Pūtangirua Pinnacles, Cape Palliser); the east side of Wellington Harbour (Eastbourne, Wainuiomata, Catchpool, Baring
/// Head), round the head of the harbour; the Ōtago Peninsula round Otago Harbour; the south
/// side of Lyttelton Harbour (Diamond Harbour, Port Levy) over Gebbies Pass; the Marlborough
/// Sounds beyond Linkwater (Kenepuru, Queen Charlotte) and, apart, the long road out to French
/// Pass and Elaine Bay from Rai Valley; Golden Bay over Tākaka Hill; Devonport round the Waitematā; the
/// Āwhitu Peninsula round the Manukau; the Pouto Peninsula round the Kaipara; Whangārei Heads
/// round Whangārei Harbour; and the west shore of Lake Taupō.
///
/// `Landmass.drivingLegsMeters` sums the straight legs through the best gateway, which is what
/// a rough drive estimate should be made from.
enum DriveArea: Hashable, Sendable {
    case open(Landmass)
    case westCoast
    case milford
    case aoraki
    case coromandel
    case noRoad
    case southWairarapa
    case wellingtonEast
    case otagoPeninsula
    case lytteltonSouth
    case marlboroughSounds
    case frenchPass
    case goldenBay
    case devonport
    case awhitu
    case pouto
    case whangareiHeads
    case taupoWest

    static func of(_ c: Coordinate) -> DriveArea {
        let land = Landmass.of(c)
        switch land {
        case .southIsland:
            if c.lat < -45.10 && c.lat > -45.75 && c.lon < 167.55 { return .noRoad }
            if c.lat < -44.40 && c.lat > -45.30 && c.lon < 168.20 { return .milford }
            if c.lat < -43.50 && c.lat > -44.00 && c.lon > 169.90 && c.lon < 170.35,
               !isWestOfMainDivide(lat: c.lat, lon: c.lon) { return .aoraki }
            if isWestOfMainDivide(lat: c.lat, lon: c.lon) { return .westCoast }
            if isOtagoPeninsula(c) { return .otagoPeninsula }
            if c.lat > -43.72 && c.lon > 172.68 && c.lon < 172.85,
               c.lat < -43.615 || (c.lon > 172.78 && c.lat < -43.598) { return .lytteltonSouth }
            if c.lat > -41.17 && c.lat < -40.70 && c.lon > 173.55 && c.lon < 173.86 { return .frenchPass }
            if c.lat > -41.25 && c.lat < -40.70 && c.lon > 173.70 && c.lon < 174.35 { return .marlboroughSounds }
            if c.lat > -40.98 && c.lat < -40.40 && c.lon > 172.40 && c.lon < 173.05 { return .goldenBay }
        case .northIsland:
            if c.lat > -37.15 && c.lat < -36.40 && c.lon > 175.35 && c.lon < 176.20 { return .coromandel }
            if c.lat < -41.25 && c.lat > -41.70 && c.lon < 175.75 && isEastOfRemutaka(c) { return .southWairarapa }
            // East of the harbour, and its mouth's eastern head (Pencarrow) south of Seatoun.
            if c.lat < -41.235 && c.lat > -41.50, c.lon > 174.86 || (c.lon > 174.84 && c.lat < -41.33) {
                return .wellingtonEast
            }
            if c.lat < -36.80 && c.lat > -36.845 && c.lon > 174.775 && c.lon < 174.83 { return .devonport }
            if c.lat < -37.04 && c.lat > -37.27 && c.lon > 174.45 && c.lon < 174.69 { return .awhitu }
            if c.lat < -36.12 && c.lat > -36.45 && c.lon > 173.90 && c.lon < 174.17 { return .pouto }
            if c.lat < -35.70 && c.lat > -35.88 && c.lon < 174.62,
               c.lon > 174.515 || (c.lat > -35.825 && c.lon > 174.36) { return .whangareiHeads }
            if c.lat < -38.55 && c.lat > -38.90 && c.lon > 175.55 && c.lon < 175.80 { return .taupoWest }
        default:
            break
        }
        return .open(land)
    }

    /// Where the area's roads meet the rest of its island.
    var gateways: [Coordinate] {
        switch self {
        case .open, .noRoad: []
        case .southWairarapa: [
            Coordinate(lat: -41.117, lon: 175.326),  // Featherston, over the Remutaka summit
            Coordinate(lat: -41.218, lon: 175.459),  // Martinborough
        ]
        case .wellingtonEast: [Coordinate(lat: -41.22, lon: 174.92)]  // Lower Hutt, the head of the harbour
        case .otagoPeninsula: [Coordinate(lat: -45.885, lon: 170.535)]  // Andersons Bay, Dunedin
        case .lytteltonSouth: [Coordinate(lat: -43.665, lon: 172.64)]  // Teddington, under Gebbies Pass
        case .marlboroughSounds: [Coordinate(lat: -41.29, lon: 173.85)]  // Linkwater
        case .frenchPass: [Coordinate(lat: -41.23, lon: 173.58)]  // Rai Valley
        case .goldenBay: [Coordinate(lat: -41.02, lon: 172.88)]  // Tākaka Hill
        case .devonport: [Coordinate(lat: -36.797, lon: 174.765)]  // Esmonde Road, Takapuna
        case .awhitu: [Coordinate(lat: -37.25, lon: 174.73)]  // Waiuku
        case .pouto: [Coordinate(lat: -35.94, lon: 173.87)]  // Dargaville
        case .whangareiHeads: [Coordinate(lat: -35.76, lon: 174.355)]  // Onerahi, Whangārei
        case .taupoWest: [
            Coordinate(lat: -38.92, lon: 175.72),  // State Highway 32 at Kuratau
            Coordinate(lat: -38.45, lon: 175.82),  // Whakamaru
        ]
        case .westCoast: [
            Coordinate(lat: -41.80, lon: 172.33),  // Buller Gorge, Murchison
            Coordinate(lat: -42.39, lon: 172.40),  // Lewis Pass
            Coordinate(lat: -42.94, lon: 171.56),  // Arthur's Pass
            Coordinate(lat: -44.61, lon: 169.26),  // Haast Pass road at Lake Hāwea
        ]
        case .aoraki: [Coordinate(lat: -44.19, lon: 170.13)]  // Pukaki, State Highway 80
        case .milford: [Coordinate(lat: -45.414, lon: 167.718)]  // Te Anau
        case .coromandel: [
            Coordinate(lat: -37.14, lon: 175.54),  // Thames
            Coordinate(lat: -37.17, lon: 175.86),  // Whangamatā road
        ]
        }
    }

    /// Minutes a slow, winding way in adds on top of the straight-line estimate, for each time
    /// a drive enters or leaves the area: the Milford Road and its tunnel, the Coromandel's
    /// coast and ranges. Calibrated on known drives; see `Landmass.drivingMinutes`.
    var slowRoadMinutes: Int {
        switch self {
        case .milford, .coromandel: 25
        case .frenchPass: 60
        case .marlboroughSounds: 25
        case .southWairarapa: 20
        case .goldenBay: 25
        case .otagoPeninsula: 15
        case .lytteltonSouth, .pouto, .whangareiHeads: 10
        case .wellingtonEast, .devonport, .awhitu: 5
        case .open, .westCoast, .aoraki, .noRoad, .taupoWest: 0
        }
    }

    var landmass: Landmass {
        switch self {
        case .open(let land): land
        case .westCoast, .milford, .aoraki, .noRoad, .otagoPeninsula, .lytteltonSouth, .marlboroughSounds, .frenchPass, .goldenBay:
            .southIsland
        case .coromandel, .southWairarapa, .wellingtonEast, .devonport, .awhitu, .pouto, .whangareiHeads, .taupoWest:
            .northIsland
        }
    }

    /// The Southern Alps' main divide, north to south, roughly: west of it is the West Coast.
    private static let divide: [(lat: Double, lon: Double)] = [
        (-40.90, 171.90), (-41.20, 172.45), (-41.75, 172.20), (-42.39, 172.40), (-42.94, 171.56),
        (-43.30, 170.80), (-43.50, 170.25), (-43.62, 170.04), (-43.85, 169.75), (-44.10, 169.35),
        (-44.40, 168.90),
    ]

    /// The crest of the Remutaka range, north to south, from the summit road to Turakirae Head.
    private static let remutaka: [(lat: Double, lon: Double)] = [
        (-41.107, 175.227), (-41.25, 175.12), (-41.37, 175.02), (-41.45, 174.93), (-41.70, 174.90),
    ]

    private static func isEastOfRemutaka(_ c: Coordinate) -> Bool {
        for (a, b) in zip(remutaka, remutaka.dropFirst()) where c.lat <= a.lat && c.lat >= b.lat {
            let t = (a.lat - c.lat) / (a.lat - b.lat)
            return c.lon > a.lon + t * (b.lon - a.lon)
        }
        return false
    }

    /// South and east of Otago Harbour, from Andersons Bay out to Taiaroa Head.
    private static func isOtagoPeninsula(_ c: Coordinate) -> Bool {
        guard c.lat > -45.95, c.lat < -45.74, c.lon > 170.53, c.lon < 170.80 else { return false }
        if c.lon > 170.712 { return true }  // east of the harbour mouth: Taiaroa, Harington Point
        // The harbour's line from the city to the mouth; the peninsula is south of it.
        let line: [(lon: Double, lat: Double)] = [(170.505, -45.885), (170.66, -45.825), (170.712, -45.795)]
        for (a, b) in zip(line, line.dropFirst()) where c.lon >= a.lon && c.lon <= b.lon {
            let t = (c.lon - a.lon) / (b.lon - a.lon)
            return c.lat < a.lat + t * (b.lat - a.lat)
        }
        return false
    }

    private static func isWestOfMainDivide(lat: Double, lon: Double) -> Bool {
        guard let first = divide.first, let last = divide.last, lat < first.lat, lat > last.lat else { return false }
        for (a, b) in zip(divide, divide.dropFirst()) where lat <= a.lat && lat >= b.lat {
            let t = (a.lat - lat) / (a.lat - b.lat)
            return lon < a.lon + t * (b.lon - a.lon)
        }
        return false
    }
}

public extension Landmass {
    /// The straight-line metres a van covers between two points: the direct distance within
    /// one drive area, or the legs through the passes or towns that join two areas (the West
    /// Coast, Milford Sound, the Coromandel). Nil when there is no road between them (another
    /// island). Feed it to `Geo.roughDriveMinutes` for an honest offline estimate.
    static func drivingLegsMeters(from a: Coordinate, to b: Coordinate) -> Double? {
        let areaA = DriveArea.of(a), areaB = DriveArea.of(b)
        guard areaA.landmass == areaB.landmass else { return nil }
        if areaA == areaB { return Geo.distance(a, b) }
        if areaA == .noRoad || areaB == .noRoad { return nil }
        let exitsA = areaA.gateways.isEmpty ? [a] : areaA.gateways
        let exitsB = areaB.gateways.isEmpty ? [b] : areaB.gateways
        var best = Double.infinity
        for ga in exitsA {
            for gb in exitsB {
                let legs = Geo.distance(a, ga) + Geo.distance(ga, gb) + Geo.distance(gb, b)
                best = min(best, legs)
            }
        }
        return best
    }

    /// A rough drive in minutes, offline: `Geo.roughDriveMinutes` over the legs from
    /// `drivingLegsMeters`, plus the slow way into Milford Sound or the Coromandel. Nil when no
    /// road joins the two points.
    ///
    /// Checked against known drives, all within 20 percent: Queenstown to Milford Sound 4 h,
    /// Te Anau to Milford 2 h, Taupō to Whakapapa 1 h 20, Haast to Wānaka 1 h 50, Picton to
    /// Kaikōura 2 h, Wellington to Masterton 1 h 40, Auckland to Whitianga 2 h 40.
    static func drivingMinutes(from a: Coordinate, to b: Coordinate) -> Int? {
        guard let legs = drivingLegsMeters(from: a, to: b) else { return nil }
        let areaA = DriveArea.of(a), areaB = DriveArea.of(b)
        let slow = areaA == areaB ? 0 : areaA.slowRoadMinutes + areaB.slowRoadMinutes
        return Geo.roughDriveMinutes(distanceMeters: legs) + slow
    }

    /// True when two points are in the same drive area, so the straight line between them is
    /// a fair guide to the road.
    static func sameDriveArea(_ a: Coordinate, _ b: Coordinate) -> Bool {
        DriveArea.of(a) == DriveArea.of(b)
    }
}

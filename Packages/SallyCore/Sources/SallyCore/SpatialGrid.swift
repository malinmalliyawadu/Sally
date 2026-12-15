import Foundation

/// A uniform latitude and longitude grid over a set of points, stored in compressed rows
/// (one flat array of points sorted by cell plus an offset per cell). Immutable once built.
///
/// Longitudes are normalised to 0..<360 before bucketing, so a data set that straddles the
/// antimeridian (the Chatham Islands sit at -176) stays contiguous. Distances themselves are
/// always computed on the sphere, so the normalisation never affects a result, only how
/// tightly the search can prune.
///
/// The search visits square rings of cells around the origin's cell. Before each ring it
/// computes a lower bound on the distance to every point not yet visited; once the worst kept
/// result is strictly better than that bound, nothing unvisited can enter the result, so the
/// answer is exactly the brute-force answer (ties broken by original index).
struct SpatialGrid: Sendable {
    private let minLat: Double
    private let minLon: Double
    private let maxLon: Double
    private let cellLat: Double
    private let cellLon: Double
    private let rows: Int
    private let cols: Int
    /// `cellStart[c] ..< cellStart[c + 1]` indexes the points of cell `c` (row-major).
    private let cellStart: [Int]
    /// Original indices (into the catalog's `places`), in cell order.
    private let items: [Int]
    private let lats: [Double]
    private let lons: [Double]
    /// Smallest cos(latitude) over all points: bounds how short a degree of longitude can be.
    private let minCosLat: Double

    var isEmpty: Bool { items.isEmpty }

    /// - Parameters:
    ///   - indices: original indices of the points, used for tie-breaking and as the result.
    ///   - coordinate: looks up a point's coordinate by original index.
    init(indices: [Int], coordinate: (Int) -> Coordinate, targetPerCell: Double = 3) {
        var pts: [(index: Int, lat: Double, lon: Double, nlon: Double)] = []
        pts.reserveCapacity(indices.count)
        for i in indices {
            let c = coordinate(i)
            guard c.lat.isFinite, c.lon.isFinite else { continue }
            pts.append((i, c.lat, c.lon, Self.normaliseLon(c.lon)))
        }
        guard !pts.isEmpty else {
            minLat = 0; minLon = 0; maxLon = 0; cellLat = 1; cellLon = 1; rows = 0; cols = 0
            cellStart = [0]; items = []; lats = []; lons = []; minCosLat = 1
            return
        }
        let loLat = pts.map(\.lat).min() ?? 0
        let hiLat = pts.map(\.lat).max() ?? 0
        let loLon = pts.map(\.nlon).min() ?? 0
        let hiLon = pts.map(\.nlon).max() ?? 0
        let maxAbsLat = min(89.9, max(abs(loLat), abs(hiLat)))
        let midCos = max(0.05, cos((loLat + hiLat) / 2 * .pi / 180))

        // Pick a square-ish cell (in ground distance) holding about `targetPerCell` points.
        let spanLat = max(hiLat - loLat, 1e-6)
        let spanLonGround = max((hiLon - loLon) * midCos, 1e-6)
        let area = spanLat * spanLonGround
        var side = sqrt(area * targetPerCell / Double(pts.count))
        side = min(max(side, 0.01), 5)
        let cLat = side
        let cLon = side / midCos

        let nRows = Int(spanLat / cLat) + 1
        let nCols = Int(max(hiLon - loLon, 0) / cLon) + 1

        minLat = loLat
        minLon = loLon
        maxLon = hiLon
        cellLat = cLat
        cellLon = cLon
        rows = nRows
        cols = nCols
        minCosLat = cos(maxAbsLat * .pi / 180)

        // Counting sort into cells.
        var counts = [Int](repeating: 0, count: nRows * nCols + 1)
        var cellOf = [Int](repeating: 0, count: pts.count)
        for (k, p) in pts.enumerated() {
            let r = Self.clamp(Int(((p.lat - loLat) / cLat).rounded(.down)), 0, nRows - 1)
            let c = Self.clamp(Int(((p.nlon - loLon) / cLon).rounded(.down)), 0, nCols - 1)
            let cell = r * nCols + c
            cellOf[k] = cell
            counts[cell + 1] += 1
        }
        for c in 0..<(nRows * nCols) { counts[c + 1] += counts[c] }
        var cursor = counts
        var outItems = [Int](repeating: 0, count: pts.count)
        var outLats = [Double](repeating: 0, count: pts.count)
        var outLons = [Double](repeating: 0, count: pts.count)
        // Points arrive in original order, so within a cell they stay in original order.
        for (k, p) in pts.enumerated() {
            let slot = cursor[cellOf[k]]
            cursor[cellOf[k]] += 1
            outItems[slot] = p.index
            outLats[slot] = p.lat
            outLons[slot] = p.lon
        }
        cellStart = counts
        items = outItems
        lats = outLats
        lons = outLons
    }

    /// The best `limit` points by `score`, best first, as (original index, real distance, score).
    ///
    /// - Parameters:
    ///   - within: points further than this real distance in metres are skipped.
    ///   - score: given the original index and the real distance, returns the ranking score
    ///     (lower is better) or nil to exclude the point. Must never return less than the
    ///     distance it is given, which is what makes the distance bound a valid score bound.
    func search(
        from origin: Coordinate,
        limit: Int,
        within: Double?,
        score: (Int, Double) -> Double?
    ) -> [Candidate] {
        guard limit > 0, !items.isEmpty, origin.lat.isFinite, origin.lon.isFinite,
              abs(origin.lat) <= 90 else { return [] }
        let oLat = origin.lat
        let oNLon = Self.normaliseLon(origin.lon)
        let ci = Int(((oLat - minLat) / cellLat).rounded(.down))
        let cj = Int(((oNLon - minLon) / cellLon).rounded(.down))
        let cosO = cos(oLat * .pi / 180)
        // Largest normalised longitude gap between the origin and any point in the grid. A
        // point's true longitude gap can be shorter going the other way round the globe.
        let lonSpanMax = max(abs(oNLon - minLon), abs(maxLon - oNLon))

        var heap = CandidateHeap(capacity: limit)

        // First ring that can touch the grid at all.
        let r0 = max(0, max(-ci, ci - (rows - 1)), max(-cj, cj - (cols - 1)))
        var r = r0
        while true {
            guard let bound = lowerBound(
                ring: r, ci: ci, cj: cj, oLat: oLat, oNLon: oNLon, cosO: cosO, lonSpanMax: lonSpanMax
            ) else { break }  // every cell visited
            if heap.isFull, let worst = heap.worst, worst.score < bound { break }
            if let within, bound > within { break }
            visitRing(r, ci: ci, cj: cj) { start, end in
                for k in start..<end {
                    let d = Geo.distance(lat1: oLat, lon1: origin.lon, lat2: lats[k], lon2: lons[k])
                    if let within, d > within { continue }
                    if heap.isFull, let worst = heap.worst, d > worst.score { continue }
                    let index = items[k]
                    guard let s = score(index, d) else { continue }
                    heap.insert(Candidate(index: index, distance: d, score: s))
                }
            }
            r += 1
        }
        return heap.sorted()
    }

    /// Lower bound in metres on the distance from the origin to any point in a cell whose
    /// Chebyshev ring index is at least `ring`. Nil when no such cell exists in the grid.
    private func lowerBound(
        ring r: Int, ci: Int, cj: Int, oLat: Double, oNLon: Double, cosO: Double, lonSpanMax: Double
    ) -> Double? {
        var bound = Double.infinity
        var any = false
        let safety = 1 - 1e-9

        // Rows below and above the visited block (rows ci-r+1 ... ci+r-1).
        if ci - r >= 0 {
            any = true
            let edge = minLat + Double(ci - r + 1) * cellLat
            let dLat = max(0, oLat - edge)
            bound = min(bound, Geo.earthRadiusMeters * dLat * .pi / 180)
        }
        if ci + r <= rows - 1 {
            any = true
            let edge = minLat + Double(ci + r) * cellLat
            let dLat = max(0, edge - oLat)
            bound = min(bound, Geo.earthRadiusMeters * dLat * .pi / 180)
        }
        // Columns left and right of the visited block. Haversine gives
        // h >= cos(lat1) cos(lat2) sin^2(dLon / 2) whatever the latitudes.
        func lonBound(_ gap: Double) -> Double {
            let trueGap = min(max(0, gap), max(0, 360 - lonSpanMax))
            let s = sqrt(max(0, cosO * minCosLat)) * sin(min(trueGap, 180) * .pi / 360)
            return 2 * Geo.earthRadiusMeters * asin(min(1, s))
        }
        if cj - r >= 0 {
            any = true
            let edge = minLon + Double(cj - r + 1) * cellLon
            bound = min(bound, lonBound(oNLon - edge))
        }
        if cj + r <= cols - 1 {
            any = true
            let edge = minLon + Double(cj + r) * cellLon
            bound = min(bound, lonBound(edge - oNLon))
        }
        guard any else { return nil }
        return max(0, bound * safety - 1e-6)
    }

    /// Calls `body` with the point range of every in-grid cell at Chebyshev distance `r`.
    private func visitRing(_ r: Int, ci: Int, cj: Int, _ body: (Int, Int) -> Void) {
        func cell(_ i: Int, _ j: Int) {
            guard i >= 0, i < rows, j >= 0, j < cols else { return }
            let c = i * cols + j
            let start = cellStart[c]
            let end = cellStart[c + 1]
            if start < end { body(start, end) }
        }
        if r == 0 { cell(ci, cj); return }
        let jLo = max(0, cj - r)
        let jHi = min(cols - 1, cj + r)
        if jLo <= jHi {
            for i in [ci - r, ci + r] where i >= 0 && i < rows {
                for j in jLo...jHi { cell(i, j) }
            }
        }
        let iLo = max(0, ci - r + 1)
        let iHi = min(rows - 1, ci + r - 1)
        if iLo <= iHi {
            for j in [cj - r, cj + r] where j >= 0 && j < cols {
                for i in iLo...iHi { cell(i, j) }
            }
        }
    }

    @inline(__always)
    static func normaliseLon(_ lon: Double) -> Double {
        let l = lon.truncatingRemainder(dividingBy: 360)
        return l < 0 ? l + 360 : l
    }

    @inline(__always)
    private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }
}

struct Candidate: Sendable {
    let index: Int
    let distance: Double
    let score: Double

    /// Strict weak order: better score first, then original index.
    @inline(__always)
    static func precedes(_ a: Candidate, _ b: Candidate) -> Bool {
        a.score < b.score || (a.score == b.score && a.index < b.index)
    }
}

/// Bounded max-heap that keeps the best `capacity` candidates.
struct CandidateHeap {
    private var storage: [Candidate] = []
    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        storage.reserveCapacity(min(capacity, 1024))
    }

    var isFull: Bool { storage.count >= capacity }
    var worst: Candidate? { storage.first }

    mutating func insert(_ c: Candidate) {
        if storage.count < capacity {
            storage.append(c)
            siftUp(storage.count - 1)
        } else if let top = storage.first, Candidate.precedes(c, top) {
            storage[0] = c
            siftDown(0)
        }
    }

    func sorted() -> [Candidate] { storage.sorted(by: Candidate.precedes) }

    /// Parent is "worse or equal" than children: `precedes(child, parent)` or equal.
    private mutating func siftUp(_ i: Int) {
        var child = i
        while child > 0 {
            let parent = (child - 1) / 2
            guard Candidate.precedes(storage[parent], storage[child]) else { return }
            storage.swapAt(parent, child)
            child = parent
        }
    }

    private mutating func siftDown(_ i: Int) {
        var parent = i
        let n = storage.count
        while true {
            let l = 2 * parent + 1
            let r = l + 1
            var worst = parent
            if l < n, Candidate.precedes(storage[worst], storage[l]) { worst = l }
            if r < n, Candidate.precedes(storage[worst], storage[r]) { worst = r }
            if worst == parent { return }
            storage.swapAt(parent, worst)
            parent = worst
        }
    }
}

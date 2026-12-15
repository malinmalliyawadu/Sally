import Foundation

/// Decodes an S2 cell id to the point at its centre. Decode only; Sally never encodes.
///
/// Why this exists: Google Maps feature ids look like `0x6d0d4b4f0c0f7a9d:0x7d6b1f3a9e2c4b51`,
/// and the first half is an S2 cell id, usually written at leaf level 30. So a saved place's
/// rough position can be read straight from its URL, offline. The second half is the place's
/// `cid` and is not a cell.
///
/// The cell is not the place's exact position, whatever its level. Checked against known
/// landmarks (2026-12-15) the decoded point was typically about 100 m from the place and
/// sometimes 2 to 3 km away. Good enough to rank saved places by distance and to bias a
/// search by name; never good enough to state an exact distance or navigate to.
///
/// The maths follows the S2 geometry library (s2geometry.io, "S2 Cells"): three face bits,
/// then two bits per level along a Hilbert curve, then a single 1 bit marking the level.
/// Positions on the face go through S2's quadratic ST-to-UV projection to a point on the
/// cube, and from there to latitude and longitude.
public struct S2Cell: Hashable, Sendable {
    public let id: UInt64

    /// Cube face 0 to 5.
    public var face: Int { Int(id >> 61) }

    /// 0 (a whole face) to 30 (a leaf, the finest the grid goes).
    public var level: Int { 30 - id.trailingZeroBitCount / 2 }

    /// Nil unless `id` is a well-formed cell: face 0 to 5, and the lowest set bit (the level
    /// marker) at an even position.
    public init?(id: UInt64) {
        guard id != 0, id >> 61 <= 5, id.trailingZeroBitCount % 2 == 0 else { return nil }
        self.id = id
    }

    /// Parses `0x...` or bare hexadecimal, as Google writes the first half of a feature id.
    public init?(hex: some StringProtocol) {
        var digits = Substring(hex)
        if digits.hasPrefix("0x") || digits.hasPrefix("0X") { digits = digits.dropFirst(2) }
        guard !digits.isEmpty, digits.count <= 16, let value = UInt64(digits, radix: 16) else { return nil }
        self.init(id: value)
    }

    /// The centre of the cell, in degrees.
    public var center: Coordinate {
        // Walk the Hilbert curve from the face down to this cell's level, collecting the
        // (i, j) position of the cell within the face grid of 2^30 by 2^30 leaves.
        var orientation = face & 1
        var i: UInt64 = 0
        var j: UInt64 = 0
        let levels = level
        for k in 0..<levels {
            let position = Int((id >> UInt64(59 - 2 * k)) & 3)
            let ij = Int((Self.positionToIJ >> UInt32((orientation * 4 + position) * 2)) & 3)
            i = (i << 1) | UInt64(ij >> 1)
            j = (j << 1) | UInt64(ij & 1)
            orientation ^= Int((Self.positionToOrientation >> UInt32(position * 2)) & 3)
        }
        // Centre of a level-L cell in leaf units: (index + 0.5) * cell size.
        let cellSize = Double(UInt64(1) << UInt64(30 - levels))
        let scale = Double(UInt64(1) << 30)
        let s = (Double(i) + 0.5) * cellSize / scale
        let t = (Double(j) + 0.5) * cellSize / scale
        let (x, y, z) = Self.faceUVToXYZ(face, Self.stToUV(s), Self.stToUV(t))
        let lat = atan2(z, (x * x + y * y).squareRoot()) * 180 / .pi
        let lon = atan2(y, x) * 180 / .pi
        return Coordinate(lat: lat, lon: lon)
    }

    /// Edge length in metres, roughly, for deciding whether a cell pins a place or only an area.
    public var approximateSizeMeters: Double {
        // A face is a quarter of the Earth's circumference across; each level halves it.
        (Geo.earthRadiusMeters * .pi / 2) / Double(UInt64(1) << UInt64(level))
    }

    // MARK: - S2 tables and projections

    /// Hilbert curve position (0 to 3) to (i << 1 | j), per orientation, two bits per entry at
    /// bit (orientation * 4 + position) * 2. Unpacked, the table is S2's kPosToIJ:
    /// [[0, 1, 3, 2], [0, 2, 3, 1], [3, 2, 0, 1], [3, 1, 0, 2]].
    private static let positionToIJ: UInt32 = 0x874B_78B4
    /// How each position changes the orientation of the sub-curve inside it, two bits per
    /// position. Unpacked, S2's kPosToOrientation: [1, 0, 0, 3].
    private static let positionToOrientation: UInt32 = 0xC1

    /// S2's quadratic projection, which keeps cells close to equal area.
    private static func stToUV(_ s: Double) -> Double {
        s >= 0.5 ? (4 * s * s - 1) / 3 : (1 - 4 * (1 - s) * (1 - s)) / 3
    }

    private static func faceUVToXYZ(_ face: Int, _ u: Double, _ v: Double) -> (Double, Double, Double) {
        switch face {
        case 0: (1, u, v)
        case 1: (-u, 1, v)
        case 2: (-u, -v, 1)
        case 3: (-1, -v, -u)
        case 4: (v, -1, -u)
        default: (v, u, -1)
        }
    }
}

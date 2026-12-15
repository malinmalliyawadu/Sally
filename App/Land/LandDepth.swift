import CoreGraphics
import Foundation

/// The depth layer of a poster, and how far each layer moves when the eye moves.
///
/// The land is drawn from a real camera, so every pixel knows how far away its ground is. When
/// the phone tilts, Sally moves the eye a little: a pixel moves by its nearness, so near ridges
/// slide across the far ones and the sky hardly moves, as through a window.
///
/// Nearness is 1 for the nearest land in frame and falls with distance (as the square root of
/// near distance over distance, so the middle distance still moves), 0 for the sky.
nonisolated enum LandDepth {
    /// Nearness of the near layer (the hill, the road, Sally and the plants): nearer than any land.
    static let nearLayer: CGFloat = 1.2

    /// How far the layers move apart, in points, between nearness 0 and 1 when the eye is at
    /// the edge of its travel. Subtle: about the width of a finger nail across the whole poster.
    static let spread = CGSize(width: 14, height: 7)

    /// The nearness that does not move, per axis. Across, it sits in the middle distance so the
    /// motion splits both ways and the overscan hides the edges. Up and down, it is the near
    /// layer, so the foot of the poster never shows a gap; the sky's top band shows above it.
    static let still = CGSize(width: 0.45, height: nearLayer)

    /// The offset of something at `nearness` for an eye at `eye` (each axis -1...1, positive
    /// to the right and down). The far moves with the eye, the near against it.
    static func offset(nearness: CGFloat, eye: CGVector) -> CGSize {
        CGSize(width: eye.dx * (still.width - nearness) * spread.width,
               height: eye.dy * (still.height - nearness) * spread.height)
    }

    /// The land shader's motion for `eye`, in points: where nearness 0 goes (`base`) and how
    /// much further each unit of nearness takes a pixel back (`span`). A pixel at nearness n
    /// moves by `base - n * span` (see `parallax_fs` in Land.msl).
    static func shaderMotion(eye: CGVector) -> (base: CGSize, span: CGSize) {
        (offset(nearness: 0, eye: eye), CGSize(width: eye.dx * spread.width, height: eye.dy * spread.height))
    }

    /// The inverse distance that counts as nearest: the nearest land in frame, ignoring the
    /// nearest half percent (a stray close pixel). From a sparse sample: the GPU does the rest
    /// (`depth_nearness` in Land.msl). Nil when there is no land.
    static func reference(inverseDistance inv: [Float], width: Int, height: Int) -> Float? {
        guard width > 0, height > 0, inv.count == width * height else { return nil }
        let step = 8
        var sample: [Float] = []
        sample.reserveCapacity((width / step + 1) * (height / step + 1))
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                let v = inv[y * width + x]
                if v > 0, v.isFinite { sample.append(v) }
            }
        }
        guard !sample.isEmpty else { return nil }
        sample.sort()
        return sample[min(sample.count - 1, sample.count * 995 / 1000)]
    }

    /// The depth image from the GPU's nearness bytes: one grey byte a pixel, 1 + 254 n for land
    /// at nearness n and 0 for the sky.
    static func image(nearness bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard bytes.count == width * height, let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

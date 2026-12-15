import CoreGraphics
import Metal
import QuartzCore
import SwiftUI
import UIKit

/// A poster's land that moves in depth when the eye moves: every pixel by its own nearness
/// (see `LandDepth`). Drawn with `parallax_fs` into a Metal layer, only when the eye or the size
/// changes, and in step with the layers around it. Shows the painted image until the first
/// frame is drawn, which is the same picture.
struct LandTiltedLand: View {
    let land: CGImage
    let depth: CGImage

    @State private var textures: LandParallaxTextures?
    @State private var drawn = false

    var body: some View {
        let motion = LandDepth.shaderMotion(eye: PosterTilt.shared.eye)
        return ZStack {
            if !drawn {
                Image(decorative: land, scale: 1).resizable()
            }
            if let textures {
                LandParallaxCanvas(textures: textures, base: motion.base, span: motion.span) { drawn = true }
            }
        }
        .task(id: ObjectIdentifier(land)) {
            drawn = false
            textures = nil
            textures = await LandParallaxTextures.make(land: land, depth: depth)
        }
    }
}

/// The land and its depth as GPU textures, made off the main thread.
nonisolated struct LandParallaxTextures: @unchecked Sendable {
    let land: MTLTexture
    let depth: MTLTexture

    static func make(land: CGImage, depth: CGImage) async -> LandParallaxTextures? {
        guard let engine = await LandEngine.shared(), engine.parallaxPipeline != nil else { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard let l = texture(land, device: engine.device, grey: false),
                  let d = texture(depth, device: engine.device, grey: true) else { return nil }
            return LandParallaxTextures(land: l, depth: d)
        }.value
    }

    /// `image` as premultiplied sRGB (or one grey byte), unchanged pixel for pixel.
    private static func texture(_ image: CGImage, device: MTLDevice, grey: Bool) -> MTLTexture? {
        let w = image.width, h = image.height
        let space = grey ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!
        let info = grey ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
        else { return nil }
        ctx.interpolationQuality = .none
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: grey ? .r8Unorm : .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead]
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: ctx.bytesPerRow)
        return t
    }
}

private struct LandParallaxCanvas: UIViewRepresentable {
    let textures: LandParallaxTextures
    let base: CGSize
    let span: CGSize
    let onFirstFrame: () -> Void

    func makeUIView(context: Context) -> LandParallaxView {
        let view = LandParallaxView()
        view.onFirstFrame = onFirstFrame
        return view
    }

    func updateUIView(_ view: LandParallaxView, context: Context) {
        view.update(textures: textures, base: base, span: span)
    }
}

final class LandParallaxView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    var onFirstFrame: (() -> Void)?
    private var textures: LandParallaxTextures?
    private var base = CGSize.zero
    private var span = CGSize.zero
    private var hasDrawn = false

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        metalLayer.isOpaque = false
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.framebufferOnly = true
        // Present with the Core Animation transaction, so the land moves in the same frame as
        // the sky and the near layer around it.
        metalLayer.presentsWithTransaction = true
        metalLayer.device = LandEngine.loaded?.device
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(textures: LandParallaxTextures, base: CGSize, span: CGSize) {
        let changed = self.textures?.land !== textures.land || base != self.base || span != self.span
        self.textures = textures
        self.base = base
        self.span = span
        if changed { draw() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        draw()
    }

    private func draw() {
        guard let textures, let engine = LandEngine.loaded, let pipeline = engine.parallaxPipeline,
              bounds.width > 0, bounds.height > 0 else { return }
        let w = textures.land.width, h = textures.land.height
        metalLayer.device = engine.device
        metalLayer.drawableSize = CGSize(width: w, height: h)
        guard let drawable = metalLayer.nextDrawable() else { return }
        let px = CGFloat(w) / bounds.width
        let py = CGFloat(h) / bounds.height
        var u = ParallaxUniforms(frame: SIMD4(Float(w), Float(h), 0, 0),
                                 motion: SIMD4(Float(base.width * px), Float(base.height * py),
                                               Float(span.width * px), Float(span.height * py)))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let cb = engine.queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<ParallaxUniforms>.stride, index: 0)
        enc.setFragmentTexture(textures.land, index: 0)
        enc.setFragmentTexture(textures.depth, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilScheduled()
        drawable.present()
        if !hasDrawn {
            hasDrawn = true
            let done = onFirstFrame
            Task { @MainActor in done?() }
        }
    }
}

/// Mirrors `ParallaxUniforms` in Land.msl.
nonisolated private struct ParallaxUniforms {
    var frame: SIMD4<Float>
    var motion: SIMD4<Float>
}

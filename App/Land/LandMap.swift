import MetalKit
import SwiftUI
import UIKit

/// The map. `overlay` is laid out over the map and updates in step with the camera, for
/// SwiftUI markers and labels: place them with `projection.point(for:)`.
struct LandMap<Overlay: View>: View {
    let controller: LandMapController
    let overlay: (LandMapProjection) -> Overlay

    init(_ controller: LandMapController, @ViewBuilder overlay: @escaping (LandMapProjection) -> Overlay) {
        self.controller = controller
        self.overlay = overlay
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            LandMapCanvas(controller: controller)
                .accessibilityElement()
                .accessibilityLabel(Text("Map of New Zealand"))
                .accessibilityValue(Text(Self.spanDescription(controller.spanKilometres)))
            overlay(controller.projection)
                .id(controller.jumps)
                .transition(.opacity.animation(.easeInOut(duration: 0.25)))
        }
        .clipped()
    }

    private static func spanDescription(_ km: Double) -> String {
        km >= 10 ? "\(Int(km.rounded())) kilometres across" : String(format: "%.1f kilometres across", km)
    }
}

extension LandMap where Overlay == EmptyView {
    init(_ controller: LandMapController) {
        self.init(controller) { _ in EmptyView() }
    }
}

/// The Metal view under the overlay.
private struct LandMapCanvas: UIViewRepresentable {
    let controller: LandMapController

    func makeUIView(context: Context) -> LandMapUIView { LandMapUIView(controller: controller) }
    func updateUIView(_ view: LandMapUIView, context: Context) { view.controller = controller }
}

/// Draws only when something changes (the MTKView is paused), lowers its resolution while
/// moving if frames run long, and stops in the background.
final class LandMapUIView: UIView, MTKViewDelegate, UIGestureRecognizerDelegate {
    var controller: LandMapController {
        didSet { if oldValue !== controller { attach() } }
    }
    private let mtk = MTKView()
    private var renderer: LandMapRenderer?
    private var engine: LandEngine?
    private var lastGPUms: Double = 0
    private var settleWork: DispatchWorkItem?

    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch(_:)))
    private lazy var rotate = UIRotationGestureRecognizer(target: self, action: #selector(onRotate(_:)))
    private lazy var tilt = UIPanGestureRecognizer(target: self, action: #selector(onTilt(_:)))
    private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(onDoubleTap(_:)))
    private lazy var twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(onTwoFingerTap(_:)))

    init(controller: LandMapController) {
        self.controller = controller
        super.init(frame: .zero)
        mtk.isPaused = true
        mtk.enableSetNeedsDisplay = true
        mtk.colorPixelFormat = LandMapRenderer.colorFormat
        mtk.depthStencilPixelFormat = LandMapRenderer.depthFormat
        mtk.sampleCount = LandMapRenderer.sampleCount
        mtk.framebufferOnly = true
        mtk.autoResizeDrawable = true
        mtk.delegate = self
        mtk.isUserInteractionEnabled = false
        let sea = LandMapInks.map(controller.light.mood).water
        backgroundColor = UIColor(red: CGFloat(sea.r), green: CGFloat(sea.g), blue: CGFloat(sea.b), alpha: 1)
        mtk.backgroundColor = backgroundColor
        addSubview(mtk)

        pan.maximumNumberOfTouches = 1
        tilt.minimumNumberOfTouches = 2
        tilt.maximumNumberOfTouches = 2
        doubleTap.numberOfTapsRequired = 2
        twoFingerTap.numberOfTouchesRequired = 2
        for g in [pan, pinch, rotate, tilt, doubleTap, twoFingerTap] as [UIGestureRecognizer] {
            g.delegate = self
            addGestureRecognizer(g)
        }
        // A two-finger vertical drag tilts; anything else with two fingers pinches and turns.
        pinch.require(toFail: tilt)
        rotate.require(toFail: tilt)

        NotificationCenter.default.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        attach()
        Task { [weak self] in
            guard let engine = await LandEngine.shared() else { return }
            self?.engineLoaded(engine)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func attach() {
        controller.redraw = { [weak self] in self?.mtk.setNeedsDisplay() }
        controller.crossfade = { [weak self] in
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.25
            self?.mtk.layer.add(fade, forKey: "jump")
        }
        if let engine { connect(engine) }
    }

    private func engineLoaded(_ engine: LandEngine) {
        self.engine = engine
        mtk.device = engine.device
        renderer = LandMapRenderer(engine: engine)
        connect(engine)
    }

    private func connect(_ engine: LandEngine) {
        controller.field = engine.field
        if controller.renderer !== renderer { controller.renderer = renderer }
        mtk.setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mtk.frame = bounds
        controller.setViewSize(bounds.size)
        mtk.setNeedsDisplay()
    }

    // MARK: - Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let renderer, let engine, let frame = controller.frame(),
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cb = engine.queue.makeCommandBuffer() else { return }
        pass.colorAttachments[0].clearColor = LandMapRenderer.clearColor(controller.light)
        renderer.encode(into: cb, pass: pass, frame: frame, light: controller.light, showsRoads: controller.showsRoads,
                        pixelSize: view.drawableSize, pointScale: Double(view.contentScaleFactor))
        cb.addCompletedHandler { [weak self] buffer in
            let ms = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
            Task { @MainActor in self?.lastGPUms = ms }
        }
        cb.present(drawable)
        cb.commit()
    }

    /// While moving, drop to 2x if frames run long; sharpen again when still.
    private func moving() {
        let native = window?.screen.scale ?? 3
        if lastGPUms > 12, mtk.contentScaleFactor > 2, native > 2 {
            mtk.contentScaleFactor = 2
        }
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.mtk.contentScaleFactor != native {
                self.mtk.contentScaleFactor = native
                self.mtk.setNeedsDisplay()
            }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    // MARK: - Gestures

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began: controller.pan(at: p, began: true)
        case .changed: controller.pan(at: p, began: false); moving()
        case .ended: controller.endGesture(velocity: g.velocity(in: self), at: p)
        case .cancelled, .failed: controller.endGesture()
        default: break
        }
    }

    private var pinchScale = 1.0
    private var rotation = 0.0
    private var twoFingerActive = 0

    @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
        pinchScale = Double(g.scale)
        twoFinger(g)
    }

    @objc private func onRotate(_ g: UIRotationGestureRecognizer) {
        rotation = Double(g.rotation)
        twoFinger(g)
    }

    private func twoFinger(_ g: UIGestureRecognizer) {
        let c = g.location(in: self)
        switch g.state {
        case .began:
            if twoFingerActive == 0 {
                pinchScale = (g as? UIPinchGestureRecognizer).map { Double($0.scale) } ?? 1
                rotation = (g as? UIRotationGestureRecognizer).map { Double($0.rotation) } ?? 0
                controller.pinchRotate(at: c, scale: pinchScale, rotation: rotation, began: true)
            }
            twoFingerActive += 1
        case .changed:
            controller.pinchRotate(at: c, scale: pinchScale, rotation: rotation, began: false)
            moving()
        case .ended, .cancelled, .failed:
            twoFingerActive = max(twoFingerActive - 1, 0)
            if twoFingerActive == 0 {
                pinchScale = 1
                rotation = 0
                controller.endGesture()
            }
        default: break
        }
    }

    @objc private func onTilt(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: controller.tilt(by: Double(g.translation(in: self).y), began: true)
        case .changed: controller.tilt(by: Double(g.translation(in: self).y), began: false); moving()
        case .ended, .cancelled, .failed: controller.endGesture()
        default: break
        }
    }

    @objc private func onDoubleTap(_ g: UITapGestureRecognizer) {
        controller.zoom(by: 2, at: g.location(in: self))
    }

    @objc private func onTwoFingerTap(_ g: UITapGestureRecognizer) {
        controller.zoom(by: 0.5, at: g.location(in: self))
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === tilt else { return true }
        // Tilt: two fingers side by side, moving up or down together.
        guard tilt.numberOfTouches == 2 else { return false }
        let a = tilt.location(ofTouch: 0, in: self), b = tilt.location(ofTouch: 1, in: self)
        let v = tilt.velocity(in: self)
        return abs(a.y - b.y) < abs(a.x - b.x) * 0.7 && abs(v.y) > abs(v.x) * 2
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (g === pinch && other === rotate) || (g === rotate && other === pinch)
    }

    // MARK: - Background

    @objc private func didEnterBackground() {
        controller.suspend()
        mtk.releaseDrawables()
    }

    @objc private func willEnterForeground() {
        mtk.setNeedsDisplay()
    }
}

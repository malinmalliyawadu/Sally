import CoreGraphics
import CoreMotion
import Foundation
import Observation

/// Where the eye looking into the posters is, from the phone turning in the hand.
///
/// Turning the phone moves the eye a little (see `LandDepth`), and it drifts back to the middle
/// within a couple of seconds once the phone is still, so a phone held at any angle, or lying
/// in a mount, rests on the poster as it was painted and stops drawing. Gyro updates run only
/// while a poster that tilts is on screen, and never with Reduce Motion or Low Power Mode on.
@MainActor @Observable
final class PosterTilt {
    static let shared = PosterTilt()

    /// -1...1 per axis: positive is the eye to the right of and below the middle of the screen.
    private(set) var eye = CGVector.zero

    /// How far the phone turns, in radians, for the eye to go most of the way to the edge.
    private static let reach = 0.18
    /// How quickly the eye drifts back to the middle, in seconds (time constant).
    private static let settle = 0.9
    /// Changes smaller than this are not shown: about a twentieth of a point.
    private static let quiet = 0.004

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var angle = SIMD2<Double>.zero
    @ObservationIgnored private var last: TimeInterval?
    @ObservationIgnored private var powerObserver: NSObjectProtocol?

    private init() {
        eye = LaunchOptions.current.tilt ?? .zero
    }

    /// A poster that tilts came on screen. Balance with `stopWatching`.
    func startWatching() {
        watchers += 1
        if powerObserver == nil {
            powerObserver = NotificationCenter.default.addObserver(
                forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { PosterTilt.shared.update() }
            }
        }
        update()
    }

    func stopWatching() {
        watchers = max(0, watchers - 1)
        update()
    }

    private var wanted: Bool {
        watchers > 0 && LaunchOptions.current.tilt == nil && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && manager.isDeviceMotionAvailable
    }

    private func update() {
        if wanted {
            guard !manager.isDeviceMotionActive else { return }
            manager.deviceMotionUpdateInterval = 1.0 / 60
            manager.startDeviceMotionUpdates(to: .main) { motion, _ in
                guard let motion else { return }
                MainActor.assumeIsolated { PosterTilt.shared.step(motion) }
            }
        } else if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
            angle = .zero
            last = nil
            if LaunchOptions.current.tilt == nil { eye = .zero }
        }
    }

    private func step(_ motion: CMDeviceMotion) {
        let now = motion.timestamp
        let dt = min(max(now - (last ?? now), 0), 1.0 / 15)
        last = now
        // Turning about the phone's long axis moves the eye across; about its short axis, up
        // and down. The right edge going away puts the eye to the left; the top coming nearer
        // puts it above.
        let rate = motion.rotationRate
        angle += SIMD2(-rate.y, -rate.x) * dt
        angle *= exp(-dt / Self.settle)
        let next = CGVector(dx: tanh(angle.x / Self.reach), dy: tanh(angle.y / Self.reach))
        if abs(next.dx) < Self.quiet, abs(next.dy) < Self.quiet {
            if eye != .zero { eye = .zero }
        } else if abs(next.dx - eye.dx) >= Self.quiet || abs(next.dy - eye.dy) >= Self.quiet {
            eye = next
        }
    }
}

import Foundation
import CoreMotion
import CoreGraphics
import UIKit
import Observation

/// One yank: a flick of the phone, already rotated into screen axes (+x right, +y up).
struct Yank {
    var direction: CGVector   // unit length
    var strength: Double      // 0...1
}

/// Reads the phone as a spirit level and fires a yank when the level is flicked *outward*.
///
/// `tilt` is where the level sits: (0, 0) is the neutral you calibrated, and the dot moves
/// toward the edge you *lift*, the way the bubble in a spirit level does. Lifting the right
/// edge moves it toward the right of the screen, whichever way the phone is turned, because
/// lifting an edge is how you yank the rope that way.
///
/// The gesture is one hand holding its end still while the other lifts and swings across, so
/// what matters is how fast the level leaves the middle, not how far the phone travelled.
/// Coming back to neutral moves the level *toward* the middle, which is how the return is
/// told apart from the yank: only outward motion counts, so recovering never pulls the
/// other way.
@MainActor
@Observable
final class MotionInput {
    private let manager = CMMotionManager()
    private(set) var isAvailable = false
    private(set) var tilt = CGVector.zero          // screen axes, y up

    @ObservationIgnored private var neutral = CGVector.zero   // device axes
    @ObservationIgnored private var wantsCalibration = true
    @ObservationIgnored private var pending: [Yank] = []
    @ObservationIgnored private var lastRadius: Double = 0
    @ObservationIgnored private var lastSampleAt: TimeInterval = 0
    @ObservationIgnored private var lastYankAt: TimeInterval = 0
    @ObservationIgnored private var orientation: UIInterfaceOrientation = .portrait

    /// How fast the level has to leave the middle to count, in level-widths per second.
    /// One level-width is the sine of the tilt angle, so 1.0 is a 90° flick.
    static let threshold = 0.75
    /// At this much it counts as a full-strength yank.
    static let fullStrength = 2.8
    /// A flick accelerates then slows; this keeps one from counting twice.
    static let refractory = 0.16

    func start() {
        refreshOrientation()
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        isAvailable = true
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            self.sample(gx: g.x, gy: g.y)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        pending.removeAll()
    }

    /// Make however the phone is being held right now the middle of the level.
    func calibrate() {
        wantsCalibration = true
        lastRadius = 0
        lastSampleAt = 0
        tilt = .zero
    }

    /// Every yank since the last call. The game drains these once a frame.
    func drainYanks() -> [Yank] {
        guard !pending.isEmpty else { return [] }
        let found = pending
        pending.removeAll()
        return found
    }

    private func sample(gx: Double, gy: Double) {
        if wantsCalibration {
            neutral = CGVector(dx: gx, dy: gy)
            wantsCalibration = false
        }
        refreshOrientation()
        let previous = tilt
        let now = CACurrentMediaTime()
        // Negated: gravity leans toward the edge that dips, the bubble toward the one that lifts.
        let here = toScreen(CGVector(dx: neutral.dx - gx, dy: neutral.dy - gy))
        tilt = here

        let radius = hypot(here.dx, here.dy)
        let dt = lastSampleAt == 0 ? 0 : now - lastSampleAt
        lastSampleAt = now
        guard dt > 0.001, dt < 0.2 else { lastRadius = radius; return }

        // Positive while the level is leaving the middle, negative while it comes back.
        let outward = (radius - lastRadius) / dt
        lastRadius = radius
        guard outward >= Self.threshold, now - lastYankAt >= Self.refractory else { return }

        let vx = (here.dx - previous.dx) / dt
        let vy = (here.dy - previous.dy) / dt
        let speed = hypot(vx, vy)
        guard speed > 0.0001 else { return }

        lastYankAt = now
        let strength = clamp((outward - Self.threshold) / (Self.fullStrength - Self.threshold), 0, 1)
        pending.append(Yank(direction: CGVector(dx: vx / speed, dy: vy / speed), strength: strength))
    }

    /// Device axes to screen axes, so the level reads the same however the phone is turned.
    private func toScreen(_ v: CGVector) -> CGVector {
        switch orientation {
        case .landscapeLeft:        // the device's top edge points to the left of the screen
            return CGVector(dx: -v.dy, dy: v.dx)
        case .landscapeRight:
            return CGVector(dx: v.dy, dy: -v.dx)
        case .portraitUpsideDown:
            return CGVector(dx: -v.dx, dy: -v.dy)
        default:
            return v
        }
    }

    private func refreshOrientation() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        else { return }
        orientation = scene.interfaceOrientation
    }
}

import Foundation
import CoreMotion
import CoreGraphics
import UIKit
import Observation

/// One sharp pull of the phone, already rotated into screen axes (+x right, +y up).
struct Yank {
    var direction: CGVector   // unit length
    var strength: Double      // 0...1
}

/// Detects yanks: short, sharp movements of the phone, which is what you actually do on a
/// rope. Holding the phone at an angle does nothing — `userAcceleration` has gravity removed,
/// so this measures how hard the phone was moved, not how it is being held.
@MainActor
@Observable
final class MotionInput {
    private let manager = CMMotionManager()
    private(set) var isAvailable = false

    @ObservationIgnored private var pending: [Yank] = []
    @ObservationIgnored private var lastYankAt: TimeInterval = 0
    @ObservationIgnored private var orientation: UIInterfaceOrientation = .portrait

    /// A movement has to beat this, in g and measured in the plane of the screen, to count.
    static let threshold = 0.85
    /// At this much it counts as a full-strength yank.
    static let fullStrength = 2.4
    /// One pull of the rope accelerates then decelerates; this keeps it from counting twice.
    static let refractory = 0.22

    func start() {
        refreshOrientation()
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        isAvailable = true
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let a = motion?.userAcceleration else { return }
            self.consider(ax: a.x, ay: a.y)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        pending.removeAll()
    }

    /// Every yank since the last call. The game drains these once a frame.
    func drainYanks() -> [Yank] {
        guard !pending.isEmpty else { return [] }
        let found = pending
        pending.removeAll()
        return found
    }

    private func consider(ax: Double, ay: Double) {
        // Only movement in the plane of the screen has a direction the game can use.
        let magnitude = hypot(ax, ay)
        guard magnitude >= Self.threshold else { return }
        let now = CACurrentMediaTime()
        guard now - lastYankAt >= Self.refractory else { return }
        lastYankAt = now
        refreshOrientation()
        let unit = CGVector(dx: ax / magnitude, dy: ay / magnitude)
        let strength = clamp((magnitude - Self.threshold) / (Self.fullStrength - Self.threshold), 0, 1)
        pending.append(Yank(direction: toScreen(unit), strength: strength))
    }

    /// Device axes to screen axes, so "yank toward the arrow" holds however the phone is turned.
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

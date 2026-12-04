import Foundation
import CoreGraphics

/// All tunable numbers in one place. Distances are in world points.
enum GameConfig {
    static let dotRadius: Double = 30
    static let dotSpacing: Double = 84        // distance between neighbouring dots on the rope
    static let linearGap: Double = 100        // distance from the knot to the first dot on each side
    static let goalDistance: Double = 250     // the knot must travel this far to win

    // The rope only ever moves on tugs: a yank of the phone, a swipe, or the button.
    static let tugImpulse: Double = 75        // velocity added by one tug
    static let tugCooldown: Double = 0.10     // shortest gap between tugs, whatever the source
    static let maxYankTugs = 2                // tugs a full-strength yank is worth
    static let damping: Double = 2.4          // the rope surges and settles rather than drifting
    static let maxSpeed: Double = 480

    static let countdownMs: Double = 3500
    static let statePublishInterval: Double = 1.0 / 12.0
    static let inputSendInterval: Double = 0.1
    static let maxPlayers = 16
}

/// Where things sit in world space. Shared by the simulation and the renderer.
enum Layout {
    /// Slot 0 is nearest the knot, counting outward along that team's side of the rope.
    static func position(team: Team, slot: Int, ropeX: Double) -> CGPoint {
        let distance = GameConfig.linearGap + Double(slot) * GameConfig.dotSpacing
        return CGPoint(x: ropeX + team.pullSign * distance, y: 0)
    }
}

func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }

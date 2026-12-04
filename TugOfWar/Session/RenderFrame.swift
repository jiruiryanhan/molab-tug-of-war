import Foundation
import CoreGraphics

/// One player dot as the renderer needs it.
struct DotSprite: Identifiable {
    var id: String
    var position: CGPoint          // world space
    var team: Team
    var initials: String
    var name: String
    var isMe: Bool
}

/// Snapshot of everything the game view draws, rebuilt every display frame.
struct RenderFrame {
    var status: RoomStatus = .lobby
    var ropeX: Double = 0                        // where the knot sits
    var dots: [DotSprite] = []
    var myId = ""
    var myTeam: Team = .red
    var amParticipating = false
    var pullDirectionWorld: CGVector = .zero
    var pullDirectionScreen: CGVector = .zero    // unit, screen axes, y up
    var myYank: Double = 0          // 1 right after a tug, fading back to 0
    var tilt: CGVector = .zero      // where the level sits, screen axes, y up
    var camera = CameraState()
    var countdownSeconds: Int?
    var redCount = 0
    var blueCount = 0
    var waitingCount = 0
    var winner: Team?
    var tugPulse: Double = 0       // 1 right after a tug, fading to 0
    var isConnected = true
}

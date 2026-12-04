import Foundation

/// A participant as the simulation sees it.
struct EnginePlayer {
    var id: String
    var team: Team
    var tugs: Int
}

enum RoundOutcome: Equatable {
    case winner(Team)
}

/// Host-authoritative physics. Pure value type: feed it tugs, it advances the state.
///
/// Nothing moves the rope except tugs. Each one adds an impulse toward that team's goal and
/// the rope has friction, so the knot surges on a pull and settles between them.
struct GameEngine {
    private(set) var state: GameState
    private var lastTugs: [String: Int] = [:]

    init(state: GameState) {
        self.state = state
    }

    mutating func step(dt rawDt: Double, players: [EnginePlayer]) -> RoundOutcome? {
        let dt = clamp(rawDt, 0, 0.05)
        state.elapsed += dt

        var impulse = 0.0
        for p in players {
            impulse += p.team.pullSign * Double(consumeTugs(p)) * GameConfig.tugImpulse
        }
        state.vx += impulse
        state.vx *= max(0, 1 - GameConfig.damping * dt)
        state.vx = clamp(state.vx, -GameConfig.maxSpeed, GameConfig.maxSpeed)
        state.x += state.vx * dt

        if state.x <= -GameConfig.goalDistance {
            state.x = -GameConfig.goalDistance; state.vx = 0
            return .winner(.red)
        }
        if state.x >= GameConfig.goalDistance {
            state.x = GameConfig.goalDistance; state.vx = 0
            return .winner(.blue)
        }
        return nil
    }

    /// Tug counters are monotonic per round; only count the ones we have not seen yet.
    /// The first sighting is the baseline (already applied by the previous host when this
    /// engine was created on a host hand-over), and the watermark never goes down (a missing
    /// or stale input must not replay a whole round of tugs).
    private mutating func consumeTugs(_ p: EnginePlayer) -> Int {
        guard let prev = lastTugs[p.id] else {
            lastTugs[p.id] = p.tugs
            return 0
        }
        guard p.tugs > prev else { return 0 }
        lastTugs[p.id] = p.tugs
        return p.tugs - prev
    }
}

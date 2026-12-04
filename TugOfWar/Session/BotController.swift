import Foundation

/// Practice opponents. Bots are ordinary players as far as the room is concerned: they
/// get a player record and write their own `inputs/{id}` through the same transport.
@MainActor
final class BotController {
    let transport: RoomTransport
    let code: String
    private(set) var ids: [String] = []

    private var nerve: [String: Double] = [:]      // how eager this bot is, 0...1
    private var tugs: [String: Int] = [:]
    private var nextTug: [String: TimeInterval] = [:]
    private var nextMood: [String: TimeInterval] = [:]
    private var lastWrite: TimeInterval = 0
    private var wasPlaying = false

    static let names = ["Ada", "Bo", "Cy", "Dee", "Eli", "Flo", "Gus", "Hal", "Ivy", "Jo", "Kai", "Lu", "Mo", "Nia", "Ox"]

    init(transport: RoomTransport, code: String) {
        self.transport = transport
        self.code = code
    }

    func join(count: Int, myTeam: Team) {
        for i in 0..<count {
            let id = "bot-\(i)"
            let rec = PlayerRecord(id: id, name: "Bot " + Self.names[i % Self.names.count], photo: nil,
                                   team: i % 2 == 0 ? myTeam.other : myTeam, slot: -1,
                                   joinedAt: transport.serverNow + Double(i + 1))
            transport.set(RoomPaths.player(code, id), value: RTCodec.encode(rec))
            ids.append(id)
            nerve[id] = Double.random(in: 0.3...0.9)
        }
    }

    func tick(now: TimeInterval, playing: Bool) {
        if playing && !wasPlaying {
            // New round: the host zeroed inputs/{id}; start our counters from zero too.
            tugs = [:]; nextTug = [:]; nextMood = [:]
        }
        wasPlaying = playing
        guard playing, now - lastWrite >= 0.1 else { return }
        lastWrite = now

        var updates: [String: Any] = [:]
        var tugged = false
        for id in ids {
            // Bots pull in bursts: keen for a while, then a breather.
            if now >= (nextMood[id] ?? 0) {
                nerve[id] = Double.random(in: 0.25...0.95)
                nextMood[id] = now + Double.random(in: 1.5...4)
            }
            let want = nerve[id] ?? 0.5
            if let due = nextTug[id] {
                if now >= due {
                    tugs[id, default: 0] += (want > 0.8 && Bool.random()) ? 2 : 1
                    nextTug[id] = now + gap(want)
                    tugged = true
                }
            } else {
                nextTug[id] = now + Double.random(in: 0.2...0.8)
            }
            updates[RoomPaths.input(code, id)] = RTCodec.encode(
                PlayerInput(tugs: tugs[id] ?? 0, t: transport.serverNow))
        }
        if tugged { transport.update(updates) }
    }

    /// Gap until this bot's next tug: a keen one pulls about three times a second.
    private func gap(_ want: Double) -> Double {
        let fast = 0.3, slow = 1.3
        return (slow + (fast - slow) * want) * Double.random(in: 0.85...1.2)
    }

    func stop() { ids = [] }
}

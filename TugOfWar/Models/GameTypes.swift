import Foundation

enum Team: String, Codable {
    case red, blue

    var title: String {
        switch self {
        case .red: return "Red"
        case .blue: return "Blue"
        }
    }

    var other: Team { self == .red ? .blue : .red }

    /// Which way this team pulls the knot along the rope.
    var pullSign: Double { self == .red ? -1 : 1 }
}

enum RoomStatus: String, Codable {
    case lobby, countdown, playing, finished
}

/// `rooms/{code}/meta` – written by the host, read by everyone.
struct RoomMeta: Codable, Equatable {
    var code: String
    var hostId: String
    var status: RoomStatus
    var createdAt: Double          // server time, ms
    var startAt: Double?           // server time (ms) when the current round goes live
    var winner: String?            // "red" | "blue"
    var round: Int
}

/// `rooms/{code}/players/{uid}` – one record per phone in the room.
struct PlayerRecord: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var photo: String?             // tiny base64 JPEG, optional
    var team: Team
    var slot: Int                  // place on the rope; -1 = not in the current round
    var joinedAt: Double           // server time, ms

    var initials: String { Self.initials(for: name) }

    static func initials(for name: String) -> String {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "-" }).prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    var isParticipating: Bool { slot >= 0 }
}

/// `rooms/{code}/inputs/{uid}` – each phone's tug count, read by the host.
struct PlayerInput: Codable, Equatable {
    var tugs: Int                  // tugs so far this round (monotonic)
    var t: Double                  // server time, ms

    static let zero = PlayerInput(tugs: 0, t: 0)
}

/// `rooms/{code}/state` – the host's simulation, published ~12x per second.
struct GameState: Codable, Equatable {
    var x: Double                  // how far the knot has moved along the rope
    var vx: Double
    var seq: Int
    var elapsed: Double            // seconds since the round went live
    var t: Double                  // server time (ms) when published

    static func initial() -> GameState {
        GameState(x: 0, vx: 0, seq: 0, elapsed: 0, t: 0)
    }
}

extension GameState {
    enum CodingKeys: String, CodingKey { case x, vx, seq, elapsed, t }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0
        vx = try c.decodeIfPresent(Double.self, forKey: .vx) ?? 0
        seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
        elapsed = try c.decodeIfPresent(Double.self, forKey: .elapsed) ?? 0
        t = try c.decodeIfPresent(Double.self, forKey: .t) ?? 0
    }
}

enum RoomError: LocalizedError {
    case notFound(String)
    case offline(String)
    case full

    var errorDescription: String? {
        switch self {
        case .notFound(let code): return "No room with code \(code)."
        case .offline(let why): return why
        case .full: return "That room is full."
        }
    }
}

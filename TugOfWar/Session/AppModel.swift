import SwiftUI
import Observation

/// App-wide state: the local profile, the online connection, and the current room.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    enum OnlineStatus: Equatable {
        case connecting
        case ready
        case unavailable(String)
    }

    var profile = Profile.load() {
        didSet {
            profile.save()
            session?.updateProfile(profile)
        }
    }
    var online: OnlineStatus = .connecting
    var session: RoomSession?
    var busy = false
    var errorMessage: String?

    @ObservationIgnored private var transport: FirebaseTransport?
    @ObservationIgnored private var pendingJoinCode: String?
    @ObservationIgnored private var bootstrapped = false

    var isOnline: Bool { online == .ready }

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true
        if FirebaseBootstrap.isConfigured {
            do {
                let uid = try await AuthService.signIn()
                transport = FirebaseTransport(uid: uid)
                online = .ready
            } catch {
                online = .unavailable("Sign-in failed: \(error.localizedDescription)")
            }
        } else {
            online = .unavailable(FirebaseBootstrap.unavailableReason)
        }
        if let code = pendingJoinCode, isOnline {
            pendingJoinCode = nil
            await join(code: code)
        }
        #if DEBUG
        await applyLaunchArguments()
        #endif
    }

    #if DEBUG
    /// Debug hooks for driving the app from the command line. Either as launch arguments
    /// (`--practice=circular,teams --bots=5`) or as environment variables, which is what
    /// `simctl launch` can pass (`SIMCTL_CHILD_TUG_ROOM=TEST,linear`).
    ///
    ///   TUG_PRACTICE=mode[,teamMode]  offline round against bots
    ///   TUG_ROOM=CODE[,mode[,teamMode]]  online room with a fixed code: the first phone to
    ///                                    launch creates it, the rest join it. Lets several
    ///                                    simulators meet in one room with no typing.
    ///   TUG_BOTS=n  TUG_NAME=text  TUG_AUTOSTART=1  TUG_AUTOTUG=1
    private func applyLaunchArguments() async {
        let env = ProcessInfo.processInfo.environment
        var args = ProcessInfo.processInfo.arguments
        for (key, flag) in [("TUG_PRACTICE", "--practice="), ("TUG_BOTS", "--bots="),
                            ("TUG_ROOM", "--room="), ("TUG_NAME", "--name=")] {
            if let v = env[key] { args.append(flag + v) }
        }
        if env["TUG_AUTOSTART"] != nil { args.append("--autostart") }
        if env["TUG_AUTOTUG"] != nil { args.append("--autotug") }

        func value(_ prefix: String) -> String? {
            args.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        }
        if let name = value("--name="), !name.isEmpty { profile.name = name }

        if let spec = value("--practice=") {
            let parts = spec.split(separator: ",").map(String.init)
            await startPractice(mode: GameMode(rawValue: parts.first ?? "") ?? .linear,
                                teamMode: TeamMode(rawValue: parts.dropFirst().first ?? "") ?? .teams,
                                bots: Int(value("--bots=") ?? "") ?? 3)
        } else if let spec = value("--room=") {
            let parts = spec.split(separator: ",").map(String.init)
            guard let code = RoomCode.normalize(parts.first ?? "") else { return }
            await enterFixedRoom(code: code,
                                 mode: GameMode(rawValue: parts.dropFirst().first ?? "") ?? .linear,
                                 teamMode: TeamMode(rawValue: parts.dropFirst(2).first ?? "") ?? .teams)
        } else {
            return
        }

        session?.debugAutoTug = args.contains("--autotug")
        if args.contains("--autostart") {
            try? await Task.sleep(for: .seconds(2))
            session?.startRound()
        }
    }

    /// Join the room with this exact code, creating it if nobody has yet.
    private func enterFixedRoom(code: String, mode: GameMode, teamMode: TeamMode) async {
        guard let transport, !busy else { return }
        busy = true
        defer { busy = false }
        let s = RoomSession(code: code, transport: transport, profile: profile, isPractice: false)
        if await transport.read(RoomPaths.meta(code)) == nil {
            await s.create(mode: mode, teamMode: teamMode)
        } else {
            do { try await s.join() } catch { errorMessage = error.localizedDescription; return }
        }
        session?.leave()
        session = s
    }
    #endif

    /// `tugofwar://join/ABCD` from AirDrop or an NFC tag.
    func handle(url: URL) {
        guard let code = JoinLink.code(from: url) else { return }
        if session?.code == code { return }
        if busy {
            errorMessage = "Still joining another room. Open the link again in a moment."
            return
        }
        if session != nil { leaveRoom() }
        if isOnline {
            Task { await join(code: code) }
        } else {
            pendingJoinCode = code
            if case .unavailable(let why) = online { errorMessage = why }
        }
    }

    func createRoom(mode: GameMode, teamMode: TeamMode) async {
        guard let transport else { reportOffline(); return }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var code = RoomCode.random()
        for _ in 0..<5 {
            if await transport.read(RoomPaths.meta(code)) == nil { break }
            code = RoomCode.random()
        }
        let s = RoomSession(code: code, transport: transport, profile: profile, isPractice: false)
        await s.create(mode: mode, teamMode: teamMode)
        session?.leave()
        session = s
    }

    func join(code raw: String) async {
        guard let code = RoomCode.normalize(raw) else {
            errorMessage = "Room codes are 4 letters, like ABCD."
            return
        }
        guard let transport else { reportOffline(); return }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let s = RoomSession(code: code, transport: transport, profile: profile, isPractice: false)
        do {
            try await s.join()
            session?.leave()
            session = s
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func startPractice(mode: GameMode, teamMode: TeamMode, bots: Int) async {
        let t = LocalTransport()
        let s = RoomSession(code: "SOLO", transport: t, profile: profile, isPractice: true)
        await s.create(mode: mode, teamMode: teamMode)
        s.addBots(count: bots)
        session?.leave()
        session = s
    }

    func leaveRoom() {
        session?.leave()
        session = nil
    }

    private func reportOffline() {
        if case .unavailable(let why) = online {
            errorMessage = why
        } else {
            errorMessage = "Still connecting. Try again in a moment."
        }
    }
}

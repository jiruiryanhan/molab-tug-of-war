import SwiftUI
import UIKit
import Observation

/// Everything about one room: lobby membership, the host's simulation, every client's
/// interpolation and camera, and the per-frame snapshot the game view draws.
///
/// Data flow (mirrors the class MoLobby pattern of `observe(.value)` listeners):
///   meta     host -> all        room status, host id, round, winner
///   players  everyone -> all    name, photo, team, slot
///   inputs   everyone -> host   a monotonic tug count, written on every tug
///   state    host -> all        where the knot is, ~12 writes/s
@MainActor
@Observable
final class RoomSession {
    let code: String
    let transport: RoomTransport
    let isPractice: Bool
    let motion = MotionInput()

    private(set) var meta: RoomMeta?
    private(set) var players: [PlayerRecord] = []
    private(set) var display = GameState.initial()
    private(set) var camera = CameraState()
    private(set) var frame = RenderFrame()
    private(set) var avatars: [String: UIImage] = [:]
    var viewport = CGSize(width: 780, height: 300)
    var errorMessage: String?
    private(set) var closed = false
    /// DEBUG: tugs by itself, so the Simulator can play a round with no touch input.
    var debugAutoTug = false

    @ObservationIgnored private var inputs: [String: PlayerInput] = [:]
    @ObservationIgnored private var netState: GameState?
    @ObservationIgnored private var engine: GameEngine?
    @ObservationIgnored private var myInput = PlayerInput.zero
    @ObservationIgnored private var lastSentInput: PlayerInput?
    @ObservationIgnored private var lastInputSend: TimeInterval = 0
    @ObservationIgnored private var lastPublish: TimeInterval = 0
    @ObservationIgnored private var publishSeq = 0
    @ObservationIgnored private var netReceivedAt: TimeInterval = 0
    @ObservationIgnored private var tokens: [ObserverToken] = []
    @ObservationIgnored private var ticker: DisplayTicker?
    @ObservationIgnored private var bots: BotController?
    @ObservationIgnored private var lastRound = -1
    @ObservationIgnored private var hasSeenMeta = false
    @ObservationIgnored private var joined = false
    @ObservationIgnored private var myRecord: PlayerRecord?
    @ObservationIgnored private var myRecordRound = -1
    @ObservationIgnored private var hostClaimPending = false
    @ObservationIgnored private var lastTugAt: TimeInterval = -10
    @ObservationIgnored private var yankGlow: Double = 0
    /// What my own tugs should already have done to the rope, before the host says so.
    @ObservationIgnored private var predictX: Double = 0
    @ObservationIgnored private var avatarKeys: [String: String] = [:]
    @ObservationIgnored private var profile: Profile
    @ObservationIgnored private let haptic = UIImpactFeedbackGenerator(style: .rigid)

    init(code: String, transport: RoomTransport, profile: Profile, isPractice: Bool) {
        self.code = code
        self.transport = transport
        self.profile = profile
        self.isPractice = isPractice
    }

    // MARK: - Derived

    var myId: String { transport.myId }
    var isHost: Bool { meta?.hostId == myId }
    var me: PlayerRecord? { players.first { $0.id == myId } }
    var status: RoomStatus { meta?.status ?? .lobby }
    var serverNow: Double { transport.serverNow }
    var amParticipating: Bool { (me?.slot ?? -1) >= 0 }
    var canStart: Bool { isHost && players.count >= 2 && (status == .lobby || status == .finished) }
    var reds: [PlayerRecord] { players.filter { $0.team == .red } }
    var blues: [PlayerRecord] { players.filter { $0.team == .blue } }

    func player(_ id: String) -> PlayerRecord? { players.first { $0.id == id } }

    // MARK: - Lifecycle

    func create() async {
        let meta = RoomMeta(code: code, hostId: myId, status: .lobby, createdAt: serverNow,
                            startAt: nil, winner: nil, round: 0)
        transport.set(RoomPaths.room(code), value: [
            "meta": RTCodec.encode(meta),
            "state": RTCodec.encode(GameState.initial()),
        ])
        transport.onDisconnectSet(RoomPaths.meta(code) + "/hostId", value: "")
        await join(existing: meta)
    }

    func join() async throws {
        guard let any = await transport.read(RoomPaths.meta(code)),
              let meta: RoomMeta = RTCodec.decode(any) else {
            throw RoomError.notFound(code)
        }
        await join(existing: meta)
    }

    private func join(existing meta: RoomMeta) async {
        let current = (await transport.read(RoomPaths.players(code)) as? [String: Any]) ?? [:]
        let recs: [PlayerRecord] = current.values.compactMap { RTCodec.decode($0) }
        let red = recs.filter { $0.team == .red }.count
        let blue = recs.filter { $0.team == .blue }.count
        let team: Team = red < blue ? .red : (blue < red ? .blue : (Bool.random() ? .red : .blue))

        let rec = PlayerRecord(id: myId, name: profile.name, photo: profile.photo,
                               team: team, slot: -1, joinedAt: serverNow)
        myRecord = rec
        transport.set(RoomPaths.player(code, myId), value: RTCodec.encode(rec))
        transport.onDisconnectRemove(RoomPaths.player(code, myId))
        transport.onDisconnectRemove(RoomPaths.input(code, myId))
        joined = true
        self.meta = meta
        beginObserving()
    }

    func addBots(count: Int) {
        let b = BotController(transport: transport, code: code)
        b.join(count: count, myTeam: me?.team ?? myRecord?.team ?? .red)
        bots = b
    }

    private func beginObserving() {
        tokens.append(transport.observe(RoomPaths.meta(code)) { [weak self] v in self?.handleMeta(v) })
        tokens.append(transport.observe(RoomPaths.players(code)) { [weak self] v in self?.handlePlayers(v) })
        tokens.append(transport.observe(RoomPaths.state(code)) { [weak self] v in self?.handleState(v) })
        tokens.append(transport.observe(RoomPaths.inputs(code)) { [weak self] v in self?.handleInputs(v) })
        let t = DisplayTicker()
        t.handler = { [weak self] dt in self?.tick(dt: dt) }
        t.start()
        ticker = t
        motion.start()
    }

    private func stop() {
        ticker?.stop()
        ticker = nil
        motion.stop()
        for t in tokens { transport.removeObserver(t) }
        tokens = []
        bots?.stop()
    }

    func leave() {
        stop()
        let metaPath = RoomPaths.meta(code)
        if isHost {
            if let next = players.first(where: { $0.id != myId && !$0.id.hasPrefix("bot-") }) {
                transport.update([
                    metaPath + "/hostId": next.id,
                    RoomPaths.player(code, myId): NSNull(),
                    RoomPaths.input(code, myId): NSNull(),
                ])
            } else {
                transport.set(RoomPaths.room(code), value: nil)
            }
            transport.cancelDisconnectOperations(metaPath + "/hostId")
        } else {
            transport.set(RoomPaths.player(code, myId), value: nil)
            transport.set(RoomPaths.input(code, myId), value: nil)
        }
        transport.cancelDisconnectOperations(RoomPaths.player(code, myId))
        transport.cancelDisconnectOperations(RoomPaths.input(code, myId))
        joined = false
    }

    // MARK: - Incoming data

    private func handleMeta(_ v: Any?) {
        guard let m: RoomMeta = RTCodec.decode(v) else {
            if hasSeenMeta && !closed {
                closed = true
                errorMessage = "The room was closed."
                stop()
            }
            return
        }
        hasSeenMeta = true
        let previous = meta
        meta = m

        if m.round != lastRound {
            lastRound = m.round
            resetRoundLocal()
            if isHost && (m.status == .countdown || m.status == .playing) {
                engine = GameEngine(state: .initial())
            }
        } else if isHost, engine == nil, m.status == .countdown || m.status == .playing {
            // Became host mid-round (previous host left): continue from the last published state.
            engine = GameEngine(state: netState ?? .initial())
        }
        if !isHost || m.status == .lobby || m.status == .finished { engine = nil }

        if m.status != previous?.status {
            if m.status == .countdown {
                myInput = .zero
                lastSentInput = nil
                yankGlow = 0
                predictX = 0
                motion.calibrate()   // however you are holding it now is the middle
                haptic.prepare()
            }
            if m.status == .lobby {
                display = .initial()
                netState = nil
            }
        }
        checkHost()
    }

    private func resetRoundLocal() {
        engine = nil
        myInput = .zero
        lastSentInput = nil
        display = .initial()
        netState = nil
        lastTugAt = -10
        yankGlow = 0
        predictX = 0
    }

    private func handlePlayers(_ v: Any?) {
        let dict = v as? [String: Any] ?? [:]
        let recs: [PlayerRecord] = dict.values.compactMap { RTCodec.decode($0) }
        players = recs.sorted { ($0.joinedAt, $0.id) < ($1.joinedAt, $1.id) }

        if let mine = players.first(where: { $0.id == myId }) {
            myRecord = mine
            myRecordRound = meta?.round ?? -1
        } else if joined, !closed, let meta, var rec = myRecord {
            // We were dropped (reconnect after a disconnect): put ourselves back. Our old seat
            // is only valid while the round we were seated in is still running.
            if myRecordRound != meta.round || meta.status == .lobby { rec.slot = -1 }
            myRecord = rec
            transport.set(RoomPaths.player(code, myId), value: RTCodec.encode(rec))
            transport.onDisconnectRemove(RoomPaths.player(code, myId))
            transport.onDisconnectRemove(RoomPaths.input(code, myId))
            lastSentInput = nil   // inputs/{uid} was removed too; republish on the next tick
        }

        for p in players {
            if let photo = p.photo {
                if avatarKeys[p.id] != photo {
                    avatarKeys[p.id] = photo
                    avatars[p.id] = Profile.decode(photo)
                }
            } else if avatars[p.id] != nil {
                avatars[p.id] = nil
                avatarKeys[p.id] = nil
            }
        }
        checkHost()
    }

    private func handleState(_ v: Any?) {
        guard let s: GameState = RTCodec.decode(v) else { return }
        netState = s
        netReceivedAt = CACurrentMediaTime()
        if !isHost && s.seq == 0 { display = s }     // fresh round: snap, don't glide
    }

    private func handleInputs(_ v: Any?) {
        let dict = v as? [String: Any] ?? [:]
        var map: [String: PlayerInput] = [:]
        for (k, val) in dict {
            if let i: PlayerInput = RTCodec.decode(val) { map[k] = i }
        }
        inputs = map
    }

    /// If the host vanished, the longest-present player takes over (atomic compare-and-set).
    private func checkHost() {
        guard let meta, !players.isEmpty, !hostClaimPending, !closed else { return }
        let hostPresent = players.contains { $0.id == meta.hostId }
        guard !hostPresent, players.first(where: { !$0.id.hasPrefix("bot-") })?.id == myId else { return }
        hostClaimPending = true
        let oldHost = meta.hostId
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self else { return }
            defer { self.hostClaimPending = false }
            guard let m = self.meta, !self.players.contains(where: { $0.id == m.hostId }) else { return }
            let path = RoomPaths.meta(self.code) + "/hostId"
            let ok = await self.transport.compareAndSet(path, expected: { cur in
                let c = cur as? String ?? ""
                return c.isEmpty || c == oldHost
            }, value: self.myId)
            if ok { self.transport.onDisconnectSet(path, value: "") }
        }
    }

    // MARK: - Lobby actions

    func switchTeam() {
        guard let me, status == .lobby || status == .finished else { return }
        transport.set(RoomPaths.player(code, myId) + "/team", value: me.team.other.rawValue)
    }

    func shuffleTeams() {
        guard isHost else { return }
        var u: [String: Any] = [:]
        for (i, p) in players.shuffled().enumerated() {
            u[RoomPaths.player(code, p.id) + "/team"] = (i % 2 == 0 ? Team.red : .blue).rawValue
        }
        transport.update(u)
    }

    /// Host only: seat everyone on the rope, zero the inputs, and start the countdown.
    func startRound() {
        guard let meta, canStart else { return }
        let parts = Array(players.prefix(GameConfig.maxPlayers))
        var u: [String: Any] = [:]

        var red = parts.filter { $0.team == .red }
        var blue = parts.filter { $0.team == .blue }
        if red.isEmpty || blue.isEmpty {
            red = []; blue = []
            for (i, p) in parts.shuffled().enumerated() {
                if i % 2 == 0 { red.append(p) } else { blue.append(p) }
            }
        }
        for (i, p) in red.enumerated() {
            u[RoomPaths.player(code, p.id) + "/team"] = Team.red.rawValue
            u[RoomPaths.player(code, p.id) + "/slot"] = i
        }
        for (i, p) in blue.enumerated() {
            u[RoomPaths.player(code, p.id) + "/team"] = Team.blue.rawValue
            u[RoomPaths.player(code, p.id) + "/slot"] = i
        }
        for p in players where !parts.contains(where: { $0.id == p.id }) {
            u[RoomPaths.player(code, p.id) + "/slot"] = -1
        }
        for p in parts {
            u[RoomPaths.input(code, p.id)] = RTCodec.encode(PlayerInput(tugs: 0, t: serverNow))
        }
        let m = RoomPaths.meta(code)
        u[m + "/status"] = RoomStatus.countdown.rawValue
        u[m + "/startAt"] = serverNow + GameConfig.countdownMs
        u[m + "/round"] = meta.round + 1
        u[m + "/winner"] = NSNull()
        u[RoomPaths.state(code)] = RTCodec.encode(GameState.initial())
        transport.update(u)
    }

    func backToLobby() {
        guard isHost else { return }
        var u: [String: Any] = [:]
        let m = RoomPaths.meta(code)
        u[m + "/status"] = RoomStatus.lobby.rawValue
        u[m + "/winner"] = NSNull()
        u[m + "/startAt"] = NSNull()
        u[RoomPaths.state(code)] = RTCodec.encode(GameState.initial())
        for p in players { u[RoomPaths.player(code, p.id) + "/slot"] = -1 }
        transport.update(u)
    }

    private func finishRound(_ outcome: RoundOutcome, finalState: GameState) {
        var u: [String: Any] = [:]
        let m = RoomPaths.meta(code)
        u[m + "/status"] = RoomStatus.finished.rawValue
        if case .winner(let team) = outcome { u[m + "/winner"] = team.rawValue }
        publishSeq += 1
        var s = finalState
        s.seq = publishSeq
        s.t = serverNow
        u[RoomPaths.state(code)] = RTCodec.encode(s)
        transport.update(u)
        display = s
        predictX = 0
        engine = nil
    }

    // MARK: - Input

    /// Make however the phone is being held right now the middle of the level.
    func recenterTilt() { motion.calibrate() }

    /// One tug of the rope, from a yank of the phone, a swipe, a tap or the button.
    /// Everything goes through here so no input source can out-spam the others.
    func tug(_ count: Int = 1) {
        guard status == .playing, amParticipating, let me else { return }
        let now = CACurrentMediaTime()
        guard now - lastTugAt >= GameConfig.tugCooldown else { return }
        let n = max(1, count)
        myInput.tugs += n
        lastTugAt = now
        yankGlow = min(1, yankGlow + 0.5 * Double(n))
        haptic.impactOccurred(intensity: n > 1 ? 1 : 0.7)
        // A client would otherwise wait a round trip to see its own pull land.
        if !isHost {
            predictX += me.team.pullSign * GameConfig.tugImpulse * 0.22 * Double(n)
        }
    }

    func updateProfile(_ p: Profile) { profile = p }

    /// Which way my dot pulls, in world space.
    func pullDirectionWorld() -> CGVector {
        CGVector(dx: me?.team.pullSign ?? 0, dy: 0)
    }

    /// The same direction on screen: +x right, +y up, unit length.
    func pullDirectionScreen() -> CGVector {
        let d = camera.toScreen(direction: pullDirectionWorld())
        let length = hypot(d.dx, d.dy)
        guard length > 0.0001 else { return .zero }
        return CGVector(dx: d.dx / length, dy: -d.dy / length)
    }

    // MARK: - Per-frame

    private func tick(dt: Double) {
        guard let meta, !closed else { return }
        let now = CACurrentMediaTime()

        // 1. Yanks of the phone become tugs, scaled by how well they line up with the arrow.
        if status == .playing, amParticipating {
            let pullDir = pullDirectionScreen()
            for yank in motion.drainYanks() {
                let along = yank.direction.dx * pullDir.dx + yank.direction.dy * pullDir.dy
                guard along > 0.2 else { continue }   // yanking sideways or backwards does nothing
                let power = along * yank.strength
                tug(max(1, Int((power * Double(GameConfig.maxYankTugs)).rounded())))
            }
        } else {
            _ = motion.drainYanks()
        }
        yankGlow = max(0, yankGlow - dt * 1.4)
        predictX *= exp(-dt * 4.5)
        #if DEBUG
        if debugAutoTug, status == .playing, amParticipating, now - lastTugAt > 0.45 { tug() }
        #endif

        // 2. Send my tug count, throttled, and only when it changed.
        if status == .playing, amParticipating,
           now - lastInputSend >= GameConfig.inputSendInterval {
            let changed = lastSentInput.map { $0.tugs != myInput.tugs } ?? true
            if changed {
                myInput.t = serverNow
                transport.set(RoomPaths.input(code, myId), value: RTCodec.encode(myInput))
                lastSentInput = myInput
                lastInputSend = now
            }
        }

        // 3. Host: advance the simulation and publish. Client: glide toward the host's state.
        //    A host whose socket is down pauses rather than piling up writes to replay later.
        if isHost && transport.isConnected {
            if status == .countdown, let startAt = meta.startAt, serverNow >= startAt {
                transport.set(RoomPaths.meta(code) + "/status", value: RoomStatus.playing.rawValue)
                self.meta?.status = .playing
            }
            if status == .playing, var e = engine {
                // A seated player whose input node is missing (dropped connection) is skipped,
                // not zeroed, so their tug watermark survives until they are back.
                let list = players.filter { $0.slot >= 0 }.compactMap { p -> EnginePlayer? in
                    guard let inp = p.id == myId ? myInput : inputs[p.id] else { return nil }
                    return EnginePlayer(id: p.id, team: p.team, tugs: inp.tugs)
                }
                let outcome = e.step(dt: dt, players: list)
                engine = e
                display = e.state
                if let outcome {
                    finishRound(outcome, finalState: e.state)
                } else if now - lastPublish >= GameConfig.statePublishInterval {
                    publishSeq += 1
                    var s = e.state
                    s.seq = publishSeq
                    s.t = serverNow
                    transport.set(RoomPaths.state(code), value: RTCodec.encode(s))
                    lastPublish = now
                }
            }
        } else if let net = netState, status == .playing || status == .finished {
            // Glide toward the host's state, extrapolated by its velocity so the rope keeps
            // moving smoothly between updates.
            let age = clamp(now - netReceivedAt, 0, 0.3)
            let k = 1 - exp(-dt * 12)
            display.x += (net.x + net.vx * age - display.x) * k
            display.vx = net.vx
            display.elapsed = net.elapsed
            display.seq = net.seq
        }

        bots?.tick(now: now, playing: status == .playing)
        updateCamera(dt: dt)
        frame = makeFrame(meta: meta, now: now)
    }

    // MARK: - Camera

    /// Keep my dot comfortably in view together with the centre line.
    private func updateCamera(dt: Double) {
        var target = CameraState()
        target.initialized = true
        let ropeX = display.x + predictX
        var mePos = CGPoint.zero
        if amParticipating, let me {
            mePos = Layout.position(team: me.team, slot: me.slot, ropeX: ropeX)
        }
        let centre = mePos.x * 0.55
        let half = max(abs(mePos.x - centre), abs(centre)) + 90
        target.center = CGPoint(x: centre, y: 0)
        target.zoom = clamp((viewport.width / 2 - 16) / half, 0.35, 1.4)
        target.rotation = 0
        camera.approach(target, dt: dt)
    }

    private func makeFrame(meta: RoomMeta, now: TimeInterval) -> RenderFrame {
        var f = RenderFrame()
        let ropeX = display.x + predictX
        f.status = meta.status
        f.ropeX = ropeX
        f.myId = myId
        f.myTeam = me?.team ?? .red
        f.amParticipating = amParticipating
        f.pullDirectionWorld = pullDirectionWorld()
        f.pullDirectionScreen = pullDirectionScreen()
        f.myYank = yankGlow
        f.tilt = motion.tilt
        f.camera = camera
        if meta.status == .countdown, let startAt = meta.startAt {
            f.countdownSeconds = max(0, Int(ceil((startAt - serverNow) / 1000)))
        }
        f.winner = meta.winner.flatMap(Team.init(rawValue:))
        f.tugPulse = clamp(1 - (now - lastTugAt) / 0.35, 0, 1)
        f.isConnected = transport.isConnected

        var dots: [DotSprite] = []
        for p in players where p.slot >= 0 {
            if p.team == .red { f.redCount += 1 } else { f.blueCount += 1 }
            dots.append(DotSprite(id: p.id,
                                  position: Layout.position(team: p.team, slot: p.slot, ropeX: ropeX),
                                  team: p.team, initials: p.initials, name: p.name,
                                  isMe: p.id == myId))
        }
        f.dots = dots
        f.waitingCount = players.filter { $0.slot < 0 }.count
        return f
    }
}

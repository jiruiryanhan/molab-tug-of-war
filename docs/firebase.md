# How this app uses Firebase

Everything below is what the code actually does, with the file it lives in.

## The stack

| Piece | What is used | Where |
|---|---|---|
| SDK | `firebase-ios-sdk` 13.1.1 via Swift Package Manager | `TugOfWar.xcodeproj` |
| Products linked | `FirebaseAuth`, `FirebaseDatabase` — nothing else | target's package dependencies |
| Auth | anonymous sign-in | `Services/AuthService.swift` |
| Database | **Realtime Database**, not Firestore | `Services/FirebaseTransport.swift` |
| Config | `GoogleService-Info.plist`, git-ignored | `TugOfWar/` |
| Rules | one rule: signed-in users only | `database.rules.json` |

No Storage, no Firestore, no Cloud Functions, no Messaging. The whole game is one
Realtime Database subtree and an anonymous uid.

## What I took from the class examples, and what I changed

The class repos show two different stacks. I took one from each and dropped the rest.

**From MoLobby (`98-MoGallery`): the Realtime Database approach.** Same shape —
`Database.database().reference()`, `.child(path)`, `observe(.value)` with the returned
`DatabaseHandle` kept so it can be removed later. MoLobby signs in with **Google Sign-In**
(`GIDSignIn` → `GoogleAuthProvider.credential` → `Auth.auth().signIn(with:)`). I did not:
a party game should not ask four people to pick a Google account before they can pull a
rope.

**From AnonLobbyCloud (`09-AnonLobbyCloud`): anonymous auth and `Codable` records.** That
example signs in with `Auth.auth().signInAnonymously()` and decodes with Firestore's
`document.data(as:)`. I kept the anonymous sign-in and the idea of typed records, but not
**Firestore**, which is the database that example uses.

**Why Realtime Database and not Firestore.** This is the one decision that actually
mattered. Firestore bills and is designed per document write, and its guidance is roughly
one sustained write per second per document. This game writes the rope position about
twelve times a second, forever, while a round is on. Realtime Database is a single
WebSocket with a JSON tree behind it, built for exactly that: many small, frequent writes
to deep paths. Firestore would have been the wrong tool and an expensive one.

**SDK version.** The class repos pin Firebase **9.6.0** (2022). That version does not build
with Xcode 27 — its minimum Swift and C++ settings are too old. I pinned **13.1.1**, the
current release. The API I use (`Database`, `observe`, `onDisconnect`, `runTransactionBlock`,
`signInAnonymously`) is unchanged between the two, so the class code still reads the same.
One difference worth knowing: in 9.x the Codable helpers lived in a separate
`FirebaseDatabaseSwift` product; they were folded into `FirebaseDatabase` later, and I do
not use them anyway (see *Encoding* below).

**One layer the class examples do not have.** Their models call Firebase directly. Mine
talk to a protocol, `RoomTransport` (`Services/RoomTransport.swift`), with two
implementations: `FirebaseTransport` and `LocalTransport`, an in-memory tree with the same
observer semantics. That is what makes *Practice with Bots* run with no network and no
Firebase project at all, and it let me test the whole room and host loop before the config
file existed.

## Connecting

`FirebaseBootstrap.configureIfPossible()` runs in the app's `init`
(`TugOfWarApp.swift`). It deliberately does **not** call the usual bare
`FirebaseApp.configure()`:

```swift
guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
      let options = FirebaseOptions(contentsOfFile: path) else { return }
guard let url = options.databaseURL, !url.isEmpty else { … }
FirebaseApp.configure(options: options)
```

Two reasons. Without a plist the app must still launch and run practice mode, so a missing
file is a state, not a crash. And a plist downloaded *before* the Realtime Database was
created in the console has no `DATABASE_URL` — a real trap, since every call then fails at
runtime with nothing obvious on screen. The home screen says which of the two is wrong.

Then `AppModel.bootstrap()` signs in:

```swift
if let user = Auth.auth().currentUser { return user.uid }
let result = try await Auth.auth().signInAnonymously()
return result.user.uid
```

Firebase persists the anonymous user in the keychain, so the uid is stable for the life of
the install. That uid is the player's identity everywhere: it is the key under
`players/` and `inputs/`, and the value in `meta/hostId`.

`FirebaseTransport.init` then opens two standard listeners on the connection itself:

* `.info/serverTimeOffset` — the difference between this phone's clock and Firebase's.
  Every timestamp the game writes goes through `serverNow`, which is the local clock plus
  that offset, so the countdown starts at the same instant on phones whose clocks disagree.
* `.info/connected` — whether the socket is up. Used two ways: to show "Reconnecting…" in
  the HUD, and, on a drop, to call `purgeOutstandingWrites()`. Without that, a host that
  loses Wi-Fi would queue writes locally and flush them on reconnect, overwriting whatever
  the new host had already simulated.

Everything is written under one root node, `tug`, so the project can hold other things
without collision: `root = db.reference().child("tug")`.

## The data model

```
tug/rooms/{CODE}
├── meta          { code, hostId, status, createdAt, startAt, winner, round }
├── players/{uid} { id, name, photo, team, slot, joinedAt }
├── inputs/{uid}  { tugs, t }
└── state         { x, vx, seq, elapsed, t }
```

`{CODE}` is the four-letter room code, from an alphabet with I, O and 1 removed so nobody
mistypes it (`RoomCode`).

Who writes what matters, because it is what keeps the game consistent:

| Node | Written by | Rate |
|---|---|---|
| `meta` | the host only | once per state change |
| `players/{uid}` | that phone only (team, name, photo); the host also sets `slot` at the start of a round | rarely |
| `inputs/{uid}` | that phone only | on every tug, at most 10/s |
| `state` | the host only | 12/s while a round is on |

**One phone simulates.** `meta/hostId` names it. It reads everyone's `inputs`, runs the
physics, and publishes `state`. Everyone else writes only their own input and reads
`state`. Nobody else's phone can move the rope, so two phones can never disagree about
where it is.

## The sensor: the decision is made on the phone

Yes — the phone decides, locally, that a tug happened. Firebase never sees motion data.

`Services/MotionInput.swift` runs Core Motion at 60 Hz:

```swift
manager.deviceMotionUpdateInterval = 1.0 / 60.0
manager.startDeviceMotionUpdates(to: .main) { motion, _ in
    self.sample(gx: motion.gravity.x, gy: motion.gravity.y)
}
```

Each sample becomes a point on a spirit level: the in-plane part of gravity, negated and
measured from the neutral captured at the countdown, rotated into screen axes. The phone
then computes how fast that point is leaving the middle, `d|tilt| / dt`. Leaving fast
enough, and not within 0.16 s of the last one, is a yank; coming back toward the middle is
the recovery and is ignored.

That is 60 decisions a second, all of them on the device. What leaves the device is the
conclusion.

A yank is projected onto the on-screen pull direction and turned into one or two tugs.
Every input path — yank, swipe, tap, the TUG! button — funnels into one method
(`RoomSession.tug(_:)`), which holds the 0.10 s cooldown and increments one number:

```swift
myInput.tugs += n
```

## How a tug reaches Firebase

**It is sent as a running total, not as an event.** `inputs/{uid}` holds `tugs`, a counter
that only ever goes up within a round. The phone writes the new total; it never writes
"I tugged".

This is the single most important design choice in the networking, and the reason is
reliability. Realtime Database gives you last-write-wins on a path, not a queue. If the
phone sent "+1" events and one write was lost, dropped on a reconnect, or arrived out of
order, that pull would vanish or double. A total is idempotent: whatever arrives, the host
compares it with the last total it saw and applies the difference.

```swift
// RoomSession.tick, once a frame
if status == .playing, amParticipating,
   now - lastInputSend >= GameConfig.inputSendInterval {        // 0.1 s
    let changed = lastSentInput.map { $0.tugs != myInput.tugs } ?? true
    if changed {
        myInput.t = serverNow
        transport.set(RoomPaths.input(code, myId), value: RTCodec.encode(myInput))
        lastSentInput = myInput
        lastInputSend = now
    }
}
```

Two throttles: at most ten writes a second, and only when the number actually changed. A
player who is not pulling writes nothing at all.

`transport.set` is one `setValue` on `tug/rooms/{CODE}/inputs/{uid}`. One line, one path,
one small JSON object.

## How the host reads it

The host keeps a `.value` listener on the whole `inputs` node, so one callback carries
everyone:

```swift
transport.observe(RoomPaths.inputs(code)) { [weak self] v in self?.handleInputs(v) }
```

Each frame it builds the engine's input from the latest snapshot and steps the physics:

```swift
let list = players.filter { $0.slot >= 0 }.compactMap { p -> EnginePlayer? in
    guard let inp = p.id == myId ? myInput : inputs[p.id] else { return nil }
    return EnginePlayer(id: p.id, team: p.team, tugs: inp.tugs)
}
let outcome = e.step(dt: dt, players: list)
```

`GameEngine.consumeTugs` turns a total into an impulse, and it is deliberately careful:

* the **first** total it sees for a player is a baseline worth nothing, so a host that
  takes over mid-round does not replay tugs the previous host already applied;
* a total that goes **down** is ignored rather than adopted, so a missing or stale input
  can never replay a whole round of pulls as one giant lurch.

The host's own tugs skip the network entirely (`p.id == myId ? myInput : …`), so the host
has no input latency.

## How everyone else sees the rope

The host publishes `state` twelve times a second. Every phone has a `.value` listener on
it. Clients do not jump to each snapshot — they glide, and extrapolate by the velocity
that came with it:

```swift
let age = clamp(now - netReceivedAt, 0, 0.3)
let k = 1 - exp(-dt * 12)
display.x += (net.x + net.vx * age - display.x) * k
```

On top of that, a phone that is **not** the host applies its own tug locally the instant
you make it, and lets the host's state pull the rope back to the truth:

```swift
if !isHost { predictX += me.team.pullSign * GameConfig.tugImpulse * 0.22 * Double(n) }
…
predictX *= exp(-dt * 4.5)     // fades as the host's version arrives
```

Without this your own pull waits a round trip — phone → Firebase → host → Firebase → phone
— before anything moves, which is exactly the "blunt" feel it was reported as.

## Encoding

Realtime Database takes plain JSON values, not `Codable`. The class MoLobby example builds
its records by hand from `[String: Any]` dictionaries. I went through `Codable` instead,
with a six-line bridge (`RTCodec` in `RoomTransport.swift`):

```swift
static func encode<T: Encodable>(_ value: T) -> Any {
    let data = try? JSONEncoder().encode(value)
    return (try? JSONSerialization.jsonObject(with: data!, options: [.fragmentsAllowed])) ?? NSNull()
}
```

So `PlayerRecord`, `PlayerInput`, `RoomMeta` and `GameState` are ordinary Swift structs,
and the same encode/decode works for the in-memory `LocalTransport`. One Realtime Database
quirk it has to absorb: empty maps are not stored, so an absent dictionary decodes as
empty rather than failing — `GameState` has a hand-written `init(from:)` that defaults
every field.

## Multi-path writes

Starting a round has to change several things at once — everyone's slot, everyone's input
reset to zero, the status, the start time, the round number, the winner cleared, the state
reset. That is one call, not fifteen:

```swift
transport.update(u)   // root.updateChildValues(u), keys are full paths
```

`updateChildValues` with full paths is atomic in Realtime Database: all of it lands or
none of it does. Nobody ever sees half a round start.

## Presence and host hand-over

When a phone joins it registers what should happen if its socket dies:

```swift
transport.onDisconnectRemove(RoomPaths.player(code, myId))
transport.onDisconnectRemove(RoomPaths.input(code, myId))
```

The host additionally registers `onDisconnectSet(meta/hostId, "")`. These are instructions
left **on the server**, so they fire even if the app is killed.

If the host disappears, the longest-present remaining player claims the room — with a
transaction, not a plain write, because two phones can notice at the same moment:

```swift
transport.compareAndSet(metaPath + "/hostId", expected: { cur in
    let c = cur as? String ?? ""
    return c.isEmpty || c == oldHost
}, value: myId)
```

That is `runTransactionBlock` underneath, with `withLocalEvents: false` so the optimistic
local write does not make the phone believe it is the host before the server agrees. The
new host picks up from the last published `state`, which is why `state` carries velocity
and not just position.

## Rules

The authorization model is enforced in the database, not just assumed by the client. The
full file is `database.rules.json`; the shape of it:

| Path | Who may write |
|---|---|
| `rooms/{CODE}` | create it only if it does not exist and you name yourself host; delete it only if you are the host |
| `meta/hostId` | the host (hand-off or clear); anyone else only to their own uid, and only once the old host's player record is gone |
| `meta/*`, `state` | the host only |
| `players/{uid}` | that uid; the host additionally gets `team` and `slot` |
| `inputs/{uid}` | that uid; the host additionally, because it zeroes every counter at round start |

Reads stay open to any signed-in user at the room level, because `join()` has to read `meta`
before there is a player record to check it against. The room code is still the only thing
keeping strangers out of a room — but now a stranger who guesses one cannot publish the rope,
cannot change the status, cannot pull for you, and cannot rename or unseat you.

Validation covers the rest: `status` and `team` only accept their real enum values, `tugs`
must be a non-negative number, a player record's `id` must equal its own key, avatars are
capped at 40 000 base64 characters, and `$other: { ".validate": false }` at each level means
no extra keys can be smuggled in anywhere.

Two things worth knowing about how the rules engine behaves here, both of which the tests
below pinned down rather than assumed:

* `.write` **cascades downward** but `.validate` does not, so the room-level rule that
  permits creation has to be narrow enough (`!data.exists()`) that it cannot be reused to
  write anything else later.
* `.validate` is **skipped for deletes**. That is what lets the host clear `meta/winner` and
  `meta/startAt` by writing null while their validate rules demand a real value.

### Testing the rules

Rules of this shape cannot be checked by reading them. `docs/rules-test.mjs` is a matrix of
54 cases run against the Realtime Database emulator — every write the app actually performs,
each from the right uid and from the wrong one:

```
node docs/rules-test.mjs       # with the emulator on port 9077
================  54 passed, 0 failed  ================
```

It includes the four multi-path updates verbatim (`startRound`, `backToLobby`,
`finishRound`, and the host hand-off in `leave`), the whole host-migration sequence, and a
pair of canaries that fail loudly if the rules are being bypassed instead of enforced. To
run it:

```bash
npx firebase-tools emulators:start --only database --project demo-tug
```

## What it costs

Per room, while a round is on:

* the host: 12 state writes a second
* each player: at most 10 input writes a second, in practice two to four while pulling, zero
  when not
* everyone: one listener each on `meta`, `players`, `inputs`, `state`

A four-player round is roughly 25–30 small writes a second. Each payload is a handful of
numbers. This sits inside the Spark (free) plan without trouble; the same traffic in
Firestore would be far past what one document is meant to take.

## Known gaps

* A room whose players all leave without the host pressing *Leave* keeps its `meta` node.
  Nothing cleans up abandoned rooms yet.
* Photos travel as ~5 KB base64 JPEGs inside the player record, rather than through
  Firebase Storage. Fine at this size, wrong above it.

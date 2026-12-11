# Tug of War — realtime multiplayer for iPhone

MoLab final project. A real-time tug-of-war you play with friends, each on their own
iPhone. **Yank the phone toward the TUG! arrow** — short and sharp, again and again, the way
you actually pull a rope. Holding it at an angle does nothing. Swipe, tap, or hit the big
button when there is no room to swing. Every player is a round dot with a coloured border and their photo
(or initials) in the middle. The camera stays on *you* but always keeps the centre line in
view, panning and zooming smoothly as the rope moves.

One arena: two teams on one rope. Pull the knot past your goal line and you win.

Join a room two ways: **type the 4-letter code** or **open an AirDropped link**
(`tugofwar://join/ABCD`, the app's own URL scheme). There is also an offline **practice vs
bots** mode that uses the same physics and the same room logic without a network.

Written in Swift / SwiftUI (iOS 17+). The interface is plain system UI — `Form`, `List`,
system colours, SF Symbols, `Gauge`, native sheets and toolbars — so it looks like the rest
of iOS and follows light and dark mode and Dynamic Type. Only the playing field is drawn by
hand, with a SwiftUI `Canvas`. Multiplayer is Firebase **Realtime Database** with anonymous
auth, the same approach as the class MoLobby / AnonLobby examples.

## Try it

it's on TestFlight, so you dont need xcode or a firebase project:

https://testflight.apple.com/join/jfeVUNds

needs an iPhone on iOS 17 or newer. You need two phones for a real room, with one phone you can still play practice vs bots.

## Repo layout

```
TugOfWar.xcodeproj/        Xcode project (Firebase via Swift Package Manager)
TugOfWar/
  TugOfWarApp.swift        app entry; configures Firebase only if a plist is present
  Models/                  room / player / input / state records, local profile
  Engine/                  GameEngine (physics), Layout (geometry), CameraState
  Services/                RoomTransport protocol + Firebase and in-memory implementations,
                           anonymous auth, tilt input (CoreMotion), NFC, join links
  Session/                 RoomSession (lobby + host loop + interpolation + camera), bots
  Views/                   Home (Form), Lobby (List), Game canvas + HUD, results sheet
database.rules.json        Realtime Database rules (signed-in users only)
docs/demo/                 screen recordings (some show the old circular arena)
docs/ai-usage.md           AI assistance log (prompt + what was produced)
docs/proposal-week10.md    the original week-10 proposal and plan
```

## Setup

1. Open `TugOfWar.xcodeproj` in Xcode 16 or newer. Swift Package Manager fetches
   `firebase-ios-sdk` (13.x) on first open.
2. **Firebase config.** Drop a `GoogleService-Info.plist` into the `TugOfWar/` folder next to
   `Info.plist` (it is git-ignored and the synchronized folder picks it up automatically).
   Use the class project's plist from the private class repo, or create your own Firebase
   project and enable **Authentication → Anonymous** and **Realtime Database**. The plist
   must contain `DATABASE_URL`; if it doesn't, create the Realtime Database in the console
   and download the plist again. Without a plist the app still runs, but only practice mode.
3. If you use your own Firebase project, paste `database.rules.json` into
   *Realtime Database → Rules*.
4. Signing: set your team under *Signing & Capabilities*.
5. Debug builds accept launch arguments (Xcode: *Edit Scheme → Run → Arguments*) that jump
   straight into a practice round, handy for demos and for the simulator:
   `--practice=1 --bots=5 --autostart --autotug` (`--autotug` makes your
   own dot pull by itself). The same flags work as environment variables `TUG_PRACTICE`,
   `TUG_BOTS`, `TUG_AUTOSTART`, `TUG_AUTOTUG` (with `simctl launch`, prefix them with
   `SIMCTL_CHILD_`).
6. Run on real iPhones for the yank. The simulator has no motion sensors, so there you
   pull with swipes, taps and the TUG! button (the HUD says which inputs are live).

## How to play

1. Set your name and (optionally) a photo on the home screen.
2. **Host:** *Create a room* and share the code or AirDrop the link. **Others:** type the
   code or open the link.
3. In the lobby pick your team or let the host *Split Teams Randomly*.
4. 3-2-1, GO. Yank the phone toward the arrow to pull; swipe toward the arrow, tap the field
   or press **TUG!** for a burst. *recenter* re-zeroes the tilt to how you're holding the
   phone now.
5. The host can *Play again* (new random seats) or go *Back to lobby*. Late joiners watch
   and are seated in the next round. If the host leaves, the longest-present player takes
   over automatically.

## How the multiplayer works

Everything for a room lives under `tug/rooms/{CODE}` in Realtime Database:

| node | who writes | what |
|---|---|---|
| `meta` | host | `code`, `hostId`, `status` (lobby → countdown → playing → finished), `createdAt`, `startAt`, `round`, `winner` |
| `players/{uid}` | each phone | `id`, `name`, tiny base64 `photo`, `team`, `slot` (−1 = not in this round), `joinedAt` |
| `inputs/{uid}` | each phone, ≤10/s while playing | `tugs` (monotonic count for the round) and `t` |
| `state` | host, ~12/s | knot position `x` + velocity `vx`, `seq`, `elapsed`, `t` |

* **One phone simulates.** The host runs `GameEngine` at display rate and publishes
  `state`. Everyone else glides toward the latest `state`, extrapolated by its velocity, so
  the rope looks smooth between updates. The host uses its own input directly (no round
  trip). Answering the proposal's questions: yes, one phone computes the rope for everybody;
  inputs are sent at most 10×/s and only when they change; state goes out ~12×/s.
* **Presence.** Each phone registers `onDisconnect` removals for its player and input
  records, and the host registers `onDisconnect` → `hostId = ""`. If the host record
  disappears, the earliest-joined player claims `hostId` with a transaction and continues
  from the last published state. (A phone that reconnects after being dropped re-adds itself.)
* **Why Realtime Database and not Firestore.** The class MoLobby lobby already uses RTDB.
  Firestore is built for documents and recommends about one write per second per document;
  RTDB is a low-latency socket designed for exactly this kind of small, frequent update.
* **Transport abstraction.** `RoomTransport` is the tiny set of operations the game needs
  (set / update / read / observe / onDisconnect / compare-and-set). `FirebaseTransport`
  implements it with RTDB; `LocalTransport` implements it in memory. Practice mode and
  bots use the exact same `RoomSession` code path — bots are just players that write their
  own `inputs/{id}` — so the host logic is exercised even without a network.

## Physics and camera

* The rope only moves on tugs. Each one adds `75 pt/s` of velocity toward that team's goal
  and the rope has friction (velocity decays 2.4/s), so the knot surges on a pull and
  settles between them. More players pulling = more force, like real tug of war; the lobby
  keeps teams balanced. The knot wins at ±250 pt. Constants live in
  `Engine/GameConfig.swift`.
* Yanks: the phone is read as a spirit level. `MotionInput.tilt` is where the level sits —
  `(0, 0)` is the neutral captured at the countdown, and the dot moves toward the edge you
  *lift*. A yank fires when the level leaves the middle fast enough; coming back moves it
  *toward* the middle and fires nothing, which is how the recovery is told apart from the
  pull. The direction is rotated into screen axes for the current orientation and projected
  onto the TUG! arrow. See [docs/tilt-yank.md](docs/tilt-yank.md).
* Every source of tugs — yank, swipe, tap, button — goes through one 0.10 s cooldown, so the
  button cannot out-spam a yank.
* A phone that is not the host applies its own tugs locally the moment you make them and
  lets the host's state pull the rope back to the truth, so your own pull never waits for a
  round trip.
* Camera: the centre sits 55 % of the way from the centre line to your dot, and the zoom
  keeps both in view. Position and zoom ease exponentially toward their targets every frame,
  so the view never jumps.
* Rounds are played in landscape. The game screen asks iOS for a landscape interface while
  it is on screen and releases it again on the way out.

## Status

Built with Xcode 27.2. Its on TestFlight and passed app review for external testing.

tested: three simulators in one room on the real firebase project, all three agreed on who won. The database rules, with a 54 case test (`node docs/rules-test.mjs`). practice mode vs bots.

not really tested: the yank on real phones with real people, and AirDrop links. The original proposal is in [docs/proposal-week10.md](docs/proposal-week10.md).

## What I learned

The biggest one: the input is a running total, not an event. 

So everybody's phone just keeps writing how many times that I've tapped this round, and then the host just subtracts what it saw last time, which somehow makes everything easier. The real-time database is last write wins; there is no queue. If a tug was a message, two tugs landing close together means one of them is just gone.

With the total, it doesn't matter if the write gets lost, shows up twice, or the phone reconnects: the number is still correct

What counts as a "tug" took three tries.

My proposal said tilt the phone and hold it, "without shaking the phone hard". built that first. It worked and it was boring, you just lean and wait. second try was reading the phone's acceleration to catch a yank, but that measures sliding the phone sideways, and pulling a rope is more like swinging one end of it. The version in the app goes back to tilt, but only the flick counts, not the angle.

then the return stroke. Every yank has a way back, and if the way back counts you are pulling for the other team every time you level the phone. so it only looks at how fast the tilt is moving away from the middle, and ignores everything coming back. sounds obvious now, it wasnt.

one phone has to be the referee. I asked this in my proposal ("should one phone calculate the rope position for both players?") and the answer is yes, if every phone runs its own physics then every phone has its own rope.

Why not a referee in the cloud? 

The database cant run code, it only stores things and tells phones when something changed. So a cloud referee means cloud functions, and a function wakes up when something is written and then goes away, its not a loop that ticks 12 times a second. Also needs the paid plan. Or a real server, and then I have a server. So the referee is just the phone that made the room, the host.

Getting it onto testflight took about as long as a feature.

last one isnt really about code. An app like this is a very cheap way to get a whole room into something. everyone already has the phone, joining is four letters, no account, and a round is over so fast that losing costs nothing. people just go again.

## Next steps

- play it with real people. more than 3 phones, and not all on one wifi. the yank numbers in `MotionInput` were never tuned by feel, the simulator has no motion sensor
- get NFC working. Tapping a tag to join was in the plan but its switched off in the build right now
- break it on purpose. pull the host off wifi in the middle of a round and see if the takeover really holds
- tests for `GameEngine`, there are none
- old rooms never get deleted
- show how many times each person tugged on the results screen. first thing everyone asks
- maybe try the cloud referee for real, if strangers ever play this

## Sources and assistance

* Class weeks [09](https://github.com/molab-itp/content-2026-ima/blob/main/weeks/09_multi.md)
  and [10](https://github.com/molab-itp/content-2026-ima/blob/main/weeks/10_multi.md); the
  MoLobby / MoLobbyAnon / AnonLobbyCloud examples were read for their Firebase approach
  (anonymous sign-in, `observe(.value)` listeners, `onDisconnect`). Nothing from the class
  repos is copied into this repository.
* Firebase docs: [Realtime Database on iOS](https://firebase.google.com/docs/database/ios/start),
  [anonymous auth](https://firebase.google.com/docs/auth/ios/anonymous-auth).
* Apple docs: Core NFC, Core Motion, SwiftUI `Canvas`.
* AI assistance: this app was built with Claude Code; see [docs/ai-usage.md](docs/ai-usage.md)
  for the prompt and a summary of what it produced.

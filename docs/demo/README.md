# Demo recordings

Screen recordings from the iOS Simulator (iPhone 17, iOS 27), practice mode against bots.
Rounds are played in landscape; the phone turns itself over when a round starts.

| File | What it shows |
|---|---|
| `circular-ring.mp4` | Circular arena, two teams. A ring-shaped ledge with a growing hole inside and a pit outside. Everyone holds one rope, so pulling harder than the average moves you out and drags the others in. Going over either edge puts you out. |
| `linear-rope.mp4` | Team Linear. Two teams on one rope; the knot has to cross a goal line. The gauge at the top tracks it. |

In both clips the player's own pulling is driven by the debug auto-pull
(`TUG_AUTOTUG=1`), because the Simulator has no motion sensors. On a real phone the pull
comes from tilting toward the TUG! arrow.

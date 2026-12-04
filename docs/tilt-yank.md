# Yanking the rope

**Done.** This describes what shipped.

## What it replaced, twice

The first version read gravity and reported a 0…1 steady lean toward the TUG! arrow.
Holding the phone at an angle was the whole game, which is not what tug of war is — and in
the circular arena, where your pull counts only relative to everyone else's, leaning hard
while everyone else leaned hard moved you nowhere, so the input felt dead.

The second version detected a yank from `userAcceleration`: a sharp *translation* of the
phone. That was the wrong gesture. Pulling a rope is not sliding your hands sideways, it is
holding one end and swinging the other across — a **rotation**. So the detector now reads
tilt again, but reads the *flick*, not the pose.

## The level

Think of the phone as a spirit level with a ball on it. `MotionInput.tilt` is where that
ball sits: `(0, 0)` is the neutral you calibrated, and it rolls the way the phone is tipped.
It comes straight from the in-plane part of gravity, `(g.x, g.y)`, minus the neutral, so its
magnitude is the sine of the angle away from neutral — a 25° tip puts it about 0.42 out.
The vector is rotated from device axes into screen axes for the current interface
orientation, so the level reads the same with the phone turned either way in landscape.

Neutral is captured at every countdown, so whatever grip you are in when the round starts
becomes the middle, and the scope button re-captures it mid-round.

## Telling a yank from the recovery

This is the part that needs care, and the answer is the one the level suggests: **a yank
moves the ball away from the middle, the recovery brings it back.**

Each sample computes `outward = d|tilt| / dt`, how fast the ball is leaving the middle.

* `outward` large and positive → a flick. Fires a yank in the direction the ball is moving.
* `outward` negative → the ball is falling back toward neutral. Nothing fires.

So returning to neutral can never push the player the other way, however briskly you do it,
and you can settle back at your own pace between pulls. Swinging all the way through to the
far side does fire again once the ball passes the middle and starts moving out the other
way, which is right: that is a second yank.

A yank needs `outward` of at least 1.1 level-widths per second, with a 0.22 s refractory so
one flick — which accelerates then slows — cannot count twice.

## What a yank is worth

The yank's direction is projected onto the on-screen pull direction. Straight along the
arrow at full strength is two tugs, weak or crooked is one, and more than about 78° off the
arrow is nothing. Strength scales from the threshold up to 4.0 level-widths per second.

`PlayerInput` carries a monotonic `tugs` count and nothing else; the steady pull is gone
from the wire. `GameEngine.consumeTugs` turns each new tug into an impulse, so both arenas
run on impulses only:

* **Team Linear** adds `tugImpulse` of velocity per tug toward that team's goal.
* **Circular** drives radial motion by `tugs[i] − meanTug`, each player against the average
  of everyone still standing, with `radialTug` at 42 now that it is the only driver.

Every source of tugs — yank, swipe, tap, button — goes through `RoomSession.tug(_:)`, which
holds a single 0.14 s cooldown, so the button cannot out-spam a yank.

## On screen

The control bar shows the level: a dot for where the phone is tipped, a smaller mark on the
rim for the way to yank, and the bar beside it spikes on every tug and fades. Between them
you can see whether a flick registered and whether it was aimed well. Each tug also fires
haptics.

The bots yank too: how eager each one is sets the gap between its tugs, 0.34 s when it is
hugging the hole and 1.5 s when it is near the outer edge.

## Numbers to tune on a real phone

In `MotionInput`: `threshold` (1.1), `fullStrength` (4.0), `refractory` (0.22 s). In
`GameConfig`: `tugImpulse` (55), `radialTug` (42), `tugCooldown` (0.14 s), `maxYankTugs` (2).

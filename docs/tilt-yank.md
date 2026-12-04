# Tilt input: from holding a lean to yanking

**Done.** This describes the change that shipped; the steady lean is gone.

## What it replaced

The first version read gravity, worked out how far the phone leaned, and reported a 0…1
steady `pull` toward the TUG! arrow. Holding the phone at an angle was the whole game, which
is not what tug of war is — and in the circular arena, where your pull counts only relative
to everyone else's, a hard lean while everyone else leaned hard moved you nowhere, so the
input felt dead.

## What it does now

A yank is a sharp pull of the phone in some direction — the thing you actually do on a
rope. It is detected from `CMDeviceMotion.userAcceleration`, which already has gravity
removed, so it measures how hard the phone was moved, not how it is being held.

* Watch `userAcceleration` at 60 Hz.
* A yank fires when its in-plane magnitude crosses 0.85 g and no yank has fired in the last
  0.22 s, so one pull — which accelerates then decelerates — cannot register twice.
* The yank's direction is the acceleration vector, rotated from device axes into screen
  axes by the current interface orientation — the same mapping `MotionInput.screenTilt`
  already uses, so it keeps working with the phone in landscape either way up.
* Its strength is the magnitude above the threshold, clamped.
* The component of that vector along the on-screen pull direction becomes the impulse.
  Yanking sideways or backwards does little; yanking along the arrow does the most.

## What it changes in the game

`PlayerInput` carries a monotonic `tugs` count and nothing else now; the `pull` field is
gone from the wire. `GameEngine.consumeTugs` turns each new tug into an impulse, so a yank
is simply worth one or two tugs and the host loop did not change.

Both arenas run on impulses only:

* **Team Linear** adds `tugImpulse` of velocity per tug toward that team's goal. Rounds are
  choppier and more deliberate than they were with a steady force — closer to the real thing.
* **Circular** drives radial motion by `tugs[i] − meanTug`, each player against the average
  of everyone still standing, with `radialTug` raised to 42 now that it is the only driver.

Every source of tugs — yank, swipe, tap, button — goes through `RoomSession.tug(_:)`, which
holds a single 0.14 s cooldown. Without it the button would simply out-spam a yank, which is
capped at about four a second by the refractory.

The bots yank too: each one picks how eager it is from where it stands on the ledge, and
that sets the gap between its tugs (0.34 s when it is hugging the hole, 1.5 s when it is
near the outer edge).

## Keeping the button

The button stays. The simulator has no accelerometer, so it is the only way to test
multiplayer across several simulators on one Mac, and it is the fallback on any device
where motion is unavailable. The HUD already reports which inputs are live: the meter at
the bottom left reads a percentage when motion is running and "No tilt" when it is not.

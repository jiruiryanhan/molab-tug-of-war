# Tilt input: from holding a lean to yanking

## Where it stands

Tilt is wired up and working, but it is a *steady* input: `MotionInput` reads gravity,
works out how far the phone leans, and reports a 0…1 `pull` toward the TUG! arrow. The
button is a separate, discrete input: each press is one `tug`, an instant impulse.

That makes holding the phone at an angle feel like the whole game, which is not what
tug of war is. The plan is to replace the steady lean with **yanks**.

## The change

A yank is a sharp pull of the phone in some direction — the thing you actually do on a
rope. It is detected from `CMDeviceMotion.userAcceleration`, which already has gravity
removed, so it measures how hard the phone was moved, not how it is being held.

* Watch `userAcceleration` at 50–100 Hz.
* A yank fires when its magnitude crosses a threshold (around 1.2 g) and no yank has fired
  in the last ~250 ms, so one pull cannot register twice.
* The yank's direction is the acceleration vector, rotated from device axes into screen
  axes by the current interface orientation — the same mapping `MotionInput.screenTilt`
  already uses, so it keeps working with the phone in landscape either way up.
* Its strength is the magnitude above the threshold, clamped.
* The component of that vector along the on-screen pull direction becomes the impulse.
  Yanking sideways or backwards does little; yanking along the arrow does the most.

## What it changes in the game

The wire format already carries what is needed: `PlayerInput.tugs` is a monotonic count of
bursts, and `GameEngine.consumeTugs` turns each new one into an impulse. A yank becomes one
or more tugs scaled by strength, so nothing about the host loop or the protocol changes.

The steady `pull` field then drops to zero or near zero. That matters for the two arenas in
different ways:

* **Team Linear** uses `pull` as an absolute force, so removing it makes the knot move only
  on yanks. Rounds get choppier and more deliberate — closer to the real thing.
* **Circular** drives radial motion by `pull_i − meanPull`, the pull *relative* to everyone
  still standing, with tug impulses handled the same way against `meanTug`. With yanks only,
  the whole arena runs on `tugs[i] − meanTug`, which already works. Tuning
  `GameConfig.radialTug` upward will be needed once `radialForce` stops contributing.

Worth keeping in mind: because circular motion is relative to the average, a player who
leans hard while everyone else also leans hard moves nowhere. That is by design — the rope
is zero-sum — but it is also why steady tilt feels weak there today.

## Keeping the button

The button stays. The simulator has no accelerometer, so it is the only way to test
multiplayer across several simulators on one Mac, and it is the fallback on any device
where motion is unavailable. The HUD already reports which inputs are live: the meter at
the bottom left reads a percentage when motion is running and "No tilt" when it is not.

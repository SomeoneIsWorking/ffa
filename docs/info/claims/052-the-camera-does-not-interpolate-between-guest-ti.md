---
id: C052
kind: claim
status: holds
created: 2026-08-12
tags: render,interpolation,camera
depends: src/render/camera_rig.cpp#CameraRig::solve
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:58
---

## Claim

The camera does NOT interpolate between guest ticks — it exponentially damps toward a target, which is a lag filter — so 'the camera already does this' is the wrong model to copy onto entities and would give the player sprite input latency and desynchronise it from its own collision position

## Evidence

src/render/camera_rig.cpp:20-24: approach(from,to,dt,tau) returns from + (to-from)*(1-exp(-dt/tau)). k<1 for all finite dt, so the output ASYMPTOTES toward the target and never arrives; it is a first-order lag, driven by wall-clock dt and one target. Interpolation between ticks is a different operation: it is bounded by two KNOWN samples, arrives exactly on the sim frame, and adds exactly one tick of uniform latency. CameraRig::solve applies approach() to sx_/sz_ (lines 141-142) and approach_angle() to syaw_, and that is the whole of its smoothing; there is no prev/cur pair anywhere in the file. WHY COPYING IT TO ENTITIES WOULD BE A BUG, not merely imprecise: the player sprite's position is also the position the collision rule is verified against (claim C028/C030 chain). A damped sprite trails the guest's real coordinate by an unbounded, speed-dependent amount, so the character would visibly clip into walls it has already stopped against, and the lag would read as input latency. Dusklight's model is the second operation, not the first (frame_interpolation.cpp:200-206 lerps prev<->cur per key). The one thing the camera DOES already have that the entity path will need is the CUT: solve() drops have_smoothed_ on a room-key change (lines 98-101), the same role dusklight's request_presentation_sync() plays. BLIND SPOT: I did not run the camera to observe the lag, and tau is configurable — a very small framing_.smoothing makes approach() arrive within a frame and the objection quantitatively small, though still unbounded in principle.

## What would falsify it

a prev/cur pair appearing in camera_rig.cpp, i.e. the camera being rewritten to true interpolation; or a measurement showing the damped player sprite stays within a guest pixel of the guest coordinate at the game's top speed, which would make the desync objection academic rather than real

## Re-confirmed 2026-08-20

2026-08-20: CameraRig::solve still owns only sx_/sz_/syaw_ current state and applies approach/approach_angle; no prev/cur sample pair exists. Render tests and full Clang verifier pass.

## Re-confirmed 2026-08-21

Reconfirmed after continuous-world integration: full 17/17 verification passed, including render/app tests; the lighting work did not alter CameraRig::solve.

## Re-confirmed 2026-08-25

CameraRig::solve still owns one damped current target rather than a prev/cur pair; the elevation repair extends the same exponential approach from X/Z to Y, and render tests prove partial one-frame Y progress plus all three-axis map cuts. Full 25/25 Clang verifier passed.

## Re-confirmed 2026-08-27

Commit e6827ce passed render/app tests and the full 25/25 Clang verifier; CameraRig::solve remains frame-to-frame exponential pose damping and does not interpolate guest simulation state.

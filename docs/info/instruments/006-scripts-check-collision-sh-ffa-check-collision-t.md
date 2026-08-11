---
id: I006
kind: instrument
status: DISTRUSTED
created: 2026-08-11
distrusted_on: 2026-08-11
---

## Instrument

scripts/check-collision.sh + ffa --check-collision — the tile-collision rule against real play

## Validated by

Run against BOTH classes, which is the whole reason to trust it. NEGATIVE CLASS (must fail): replaying tests/fixtures/enemies.log with the OLD one-stage rule (land passable iff attr & $30) produces 26 disagreements and exit 1, each one the player walking north through a doorway cell (attr $0008, x=80) that the old rule called blocked. POSITIVE CLASS (must pass): the transcribed rule produces 0 disagreements and exit 0 over the same 14611 frames. So the check can distinguish a right rule from a wrong one on real data, and it was the wrong one that the project shipped. It also refuses the vacuous pass: 0 moves tested is exit 1, not a clean run, and the bind fails loudly when the ROM's metatile attributes are absent rather than agreeing with everything. BLIND SPOTS IT STATES ITSELF: (1) one-directional — a move the game made and the rule forbids is a falsification, but 'the player did not move' is not tested because no-input, the playfield boundary and object collision are confounders it cannot see; (2) 0 of the 361 tested moves crossed a half-tile cell, so it currently verifies the coordinate chain and the FIRST stage only, and it prints that rather than reporting clean; (3) frames that are not 8px-aligned are excluded because the game does not run the check on them either, and the count is reported (2131 of 14611 in the enemies fixture).

## Known failure modes

(none recorded yet)

## DISTRUSTED 2026-08-11

Its coordinate reconstruction is unsound, caught by instrument I007. src/probe/collision_check.cpp infers the movement direction from the observed position delta between two frames and derives D/E from that. A guest trace at $1991 shows the game evaluating D/E pairs the probe never produces — and specifically NOT the (D=0,E=14) the probe attributed to the failing map $01 moves. The cause is that the guest's movement byte carries SEVERAL direction bits at once (observed: 0, 2, 6, 8, 10, 12, 14, and 129/132/136 with bit 7) and the dispatcher at 00:06fc picks ONE heading from them by priority E>W>N>S, which is not the axis the sprite visibly moved on. WHAT THIS DOES AND DOES NOT INVALIDATE: it still DISCRIMINATES — it rejected the old one-stage rule with 26 disagreements and rejected an incorrect door implementation with 17, both correctly localised — so it is useful as a change detector. What cannot be cited is its POSITIVE result: '361 moves, 0 forbidden' is not verification of the coordinate chain, because an agreement about the wrong cell is not an agreement. FIX: take the direction from the guest's own byte (the object's movement flags, entity offset 0) and apply the dispatcher's priority order, instead of guessing from a position delta. Re-trust only after re-running against both classes.

> Every result this instrument produced is suspect until it is re-validated.

## Partly repaired, still distrusted (2026-08-11)

The heading now comes from the guest's own movement byte with the dispatcher's priority applied (`bit 0,C` east, `bit 1,C` west, `bit 2,C` north, else south — a byte with no direction bits still means south), instead of being inferred from the position delta.

**The improvement is measured, not asserted.** Dumping every coordinate the probe claims the game evaluated (`FFA_LUCENT_DEBUG=probe`, the `tested D=.. E=..` lines) and comparing against a guest trace of `$190f` gives **124 of 141 distinct (D,E) pairs present in the set the game really evaluated**. Before the fix, the coordinates behind the 17 failing moves were absent from that set entirely; those disagreements are now gone. It still discriminates in both directions: the old one-stage rule fails with 21 disagreements and exit 1, the transcribed rule passes with 0.

**Why it stays DISTRUSTED.** 17 probe coordinates are still outside the traced set, and 48 frames are excluded as "moved on an axis the dispatcher did not choose" — a bucket that should be near zero if the heading model were right. And set containment is necessary but **not sufficient**: the traced set covers every object, not just the player, so a probe coordinate can appear to match because an enemy happened to use it. A per-event comparison — same frame, same object — is the check that would settle it.

Until then its positive result (315 moves, 0 forbidden) is a change detector and must not be cited as verification.

## Per-event measurement: the frame selection is wrong, and the gate is now RED (2026-08-11)

The set-containment check above was necessary but not sufficient, so a proper per-event oracle was built: an execution hook at `checkTileCollision` filtered by `wObjectIDCopy == kPlayerSlot`, recording what the game actually passed, compared against the probe's prediction on the same frame.

On `enemies.log`: the game made **279** player calls. The probe predicted the same (D,E) on **178**, a **different** one on **zero**, predicted nothing for **101**, and predicted **128** tests the game never made.

That splits the question cleanly. **The arithmetic is right** — whenever both the probe and the game fire on the same frame, they agree, with no exceptions in 178 events. **The frame selection is wrong**, in both directions.

On `ingame.log` it is worse: the game made **zero** player collision calls while the probe counted **9 agreements**. Those moves were not collision events at all — the player was moved by a script or a warp. All nine were vacuous, and the gate now treats that as a hard failure instead of a pass, because it is the vacuous pass in its most convincing disguise: real arithmetic about frames the game never tested.

**The fix follows from the measurement**: the oracle already identifies the game's own calls exactly, so the probe should be DRIVEN BY it rather than checked against it — select frames from the guest, not from observed movement. Until then no number from this instrument means anything, and the gate says so by failing.

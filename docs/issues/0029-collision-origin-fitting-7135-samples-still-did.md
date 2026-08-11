---
id: 29
title: Collision origin: fitting 7135 samples still did not settle it
status: resolved
symptom: Best offset scores 96.9% land-passable over 7135 settled player frames, but neighbouring offsets score 92-96%
tags: collision,statistics,method
created: 2026-08-06
updated: 2026-08-11
---

The RULE is not in doubt — checkObjectTileCollisions samples (D+1,E) and (D+1,E+1), ANDs the attribute words, and checkTileCollision masks per movement mode. What is unresolved is how an objects stored pixel (x,y) becomes the D/E tile coordinates.

Fitting is the wrong tool here and the numbers say so: the player spends most of its time in open areas where neighbouring cells are also passable, so every candidate offset scores high and discrimination is poor. A 96.9% best fit that never reaches 100%, with rivals at 96%, is not an answer — it is the same shape as the earlier 5/5 fit that turned out to be noise.

Where the answer actually is: the per-frame movement code, playerCollisionHandling (bank01, reachable via its trampoline at bank00:0124), computes D/E from the object position before calling. Read that, do not fit.

Tooling in place for when it is: `ffa --replay <log> --probe-collision <out>` logs the players room and position on every settled frame (scroll 0, no transition), which produced the 7135 samples.

### Resolution (2026-08-11)
RESOLVED BY READING, and this issue's own directive was a misdirection.

"Where the answer actually is: playerCollisionHandling (bank01)" is wrong. That routine (01:4f7b) is object-vs-OBJECT collision — it dispatches on the other object's collision high nibble to .playerHit / .pushable / .scriptOnTouch and never touches a tile coordinate. Anyone who followed this instruction spent their time in the wrong bank.

The conversion is getObjectPositionAndCollisionInfo (bank00:0678), five instructions, called immediately before EVERY checkObjectTileCollisions call site (00:0716, 074b, 0783, 07ba):

    srl D x3 / dec D / dec D   ->  D = (y >> 3) - 2
    srl E x3 / dec E           ->  E = (x >> 3) - 1

and the disassembly's OWN header comment above it states "Return: D = (y / 8) - 2 / Return: E = (x / 8) - 1". It was documented in the source the whole time. Each call site then adds a direction-specific inc D/inc E, and checkObjectTileCollisions adds one more inc D (00:18c0).

WHY THE FIT COULD NOT REACH 100%, which is the part worth carrying forward: the origin was never the problem. The MODEL was wrong. This issue asserts "The RULE is not in doubt" and that assertion is what cost the time — checkTileCollision's land branch is TWO-STAGE (call_00_1a0b, 00:1a0b) and the second stage is a half-tile parity test on the coordinates, while (attr & $30)==0 branches to getDoorStatus rather than blocking. A single-mask model has no term that can express either, so NO choice of origin could ever have fitted it. 96.9% was the ceiling of a wrong model, not a noisy measurement of a right one.

METHOD LESSON: the thing this issue was most confident about — "the rule is not in doubt" — was the thing that was false, and it was falsifiable in five minutes by reading the branch it had already named. Fitting was not merely the wrong tool for finding the origin; it was measuring a hypothesis nobody had checked against the listing. When a fit plateaus below 100% with close rivals, suspect the model before the parameter.

Now transcribed in src/world/collision.cpp with an address beside every branch (claim C025), covered branch by branch in tests/world_tests.cpp with five confirming mutations, and its branch reach measured over the real ROM by tools/collision_classes.py (8 of 8 branches reached, 1864 metatiles).

NOT FINISHED, and tracked as re-frontier step reimpl-tile-collision rather than here: there is still no verification against the running game, and getDoorStatus — which decides 1040 of 1864 metatiles — is unread.

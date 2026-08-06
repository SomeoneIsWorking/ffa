---
id: 29
title: Collision origin: fitting 7135 samples still did not settle it
status: open
symptom: Best offset scores 96.9% land-passable over 7135 settled player frames, but neighbouring offsets score 92-96%
tags: collision,statistics,method
created: 2026-08-06
updated: 2026-08-06
---

The RULE is not in doubt — checkObjectTileCollisions samples (D+1,E) and (D+1,E+1), ANDs the attribute words, and checkTileCollision masks per movement mode. What is unresolved is how an objects stored pixel (x,y) becomes the D/E tile coordinates.

Fitting is the wrong tool here and the numbers say so: the player spends most of its time in open areas where neighbouring cells are also passable, so every candidate offset scores high and discrimination is poor. A 96.9% best fit that never reaches 100%, with rivals at 96%, is not an answer — it is the same shape as the earlier 5/5 fit that turned out to be noise.

Where the answer actually is: the per-frame movement code, playerCollisionHandling (bank01, reachable via its trampoline at bank00:0124), computes D/E from the object position before calling. Read that, do not fit.

Tooling in place for when it is: `ffa --replay <log> --probe-collision <out>` logs the players room and position on every settled frame (scroll 0, no transition), which produced the 7135 samples.

---
id: 70
title: Touching actors collapse into one sprite pile
status: resolved
symptom: Player, follower, and attacks standing near one another render as one red overlapping character pile in the HD-2D view.
tags: render,sprites,oam,metasprite,root-cause
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

The shipping `build_sprite_batch` treated visible hardware OAM rectangles as the source of actor identity. It first assigned each rectangle to the nearest WRAM entity inside a 24-pixel Manhattan radius, then grouped touching leftovers. In the reported save, player slots 8/9 and follower slots 14/15 were all close enough to select the player owner, so two semantic objects became one billboard. OAM contains pieces, not ownership, and no geometric radius can reconstruct that missing relation.

A static recomputation from current coordinates was also rejected: WRAM position can advance one PPU frame before `setMetaspriteForObject` latches the next frame, so that recomputation drew a future animation pose.

## Resolution

`NativeActorState` observes `setMetaspriteForObject` at its semantic input boundary and stages the
object slot, mapped ROM bank, metasprite table entry, tile slots, and resolved attributes without
reading shadow OAM. The staged model is committed at the shared post-VBlank `$0074` presentation
boundary. Shipping geometry is built only from those presented per-object selections plus semantic
WRAM positions; hardware OAM remains an explicit differential oracle.

The explicit `--check-native-actors` headless oracle compares the exact presented model without
feeding OAM into rendering. A 2,936-step crossing replay compared 5/5 actors with 0 differences; an
active attack frame compared 3/3 with 0 differences. The original two-actor reproduction renders 8
quads from 2 actors with zero OAM inputs, and attack fragments cannot move the player/camera anchor.

---
id: 89
title: Hybrid runtime cannot own a standalone AoM-shaped game
status: investigating
symptom: FFA state cannot drive AoM geometry, while the AoM runtime would make the product an AoM port rather than a new FFA-style game
tags: native-game,architecture,aom,ffa,geometry,state
created: 2026-08-28
updated: 2026-08-28
---

## Root cause

The two source games disagree on traversal coordinates, collision surfaces, room transitions, actor/script placement, camera contracts, and progression state. A coordinate adapter can align pictures but cannot make either game runtime authoritative for the other world.

## Proper fix

Build one standalone native game runtime. It owns simulation, player/combat/progression state, saves, and traversal. A user-supplied AoM archive is converted into a private whole-world geometry/collision cache; a user-supplied FFA image supplies presentation art and design reference. Neither original runtime executes in the shipping path.

## First acceptance slice

Load the exact private M0000 visual/collision cache, spawn a native player on its collision surface, move across a real room boundary, and render the result with FFA-derived art. The embedded FFA and existing AoM port remain development oracles only.

### Note (2026-08-28)
User clarified the product identity: this is a native 3D remake of FFA, not a new game design and not an AoM reskin. FFA is authoritative for feel, mechanics, combat, progression, actors, art, dialogue, and UI. AoM contributes the corresponding 3D world layout/geometry only. The native simulation must reimplement FFA semantics in that space rather than ingest live guest state.

### Progress (2026-08-28)

The incompatible-runtime bridge has been removed from the new path. `game/native_simulation` owns
the first FFA-evidenced movement rule independently of `ffa_gb`; `world/aom_world_geometry` loads a
versioned private cache independently of either runtime. Real M0000 validation preserved 272/272
room states, 146,346 visual triangles, and 75,143 collision triangles. The acceptance slice is not
resolved: native traversal policy, input/session wiring, FFA presentation, and rendering the real
cache are still missing.

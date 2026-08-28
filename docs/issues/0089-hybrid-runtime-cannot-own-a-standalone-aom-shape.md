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
room states, 146,346 visual triangles, and 75,143 collision triangles.

`app/native_game_session` now joins those owners through AoM's evidenced floor/wall masks and
30-unit step-height rule. `ffa-native-world` links no guest library, renders exact imported visual
triangles, and decodes the FFA player pose directly from the hash-validated user ROM. At the real
M0000 plateau anchor, 64 requested right ticks grounded at Y=5 and stopped at X=78.9375 rather than
crossing the authored X=79 wall; the before/blocked frames are retained under
`scratch/screenshots/native-aom-world-movement-compare.png`.

The first acceptance slice is achieved. `app/player_input` now supplies one keyboard/gamepad
contract to both the oracle and native paths, while `app/native_world_window` owns the standalone
fixed-tick event/render loop. On the real cache, the native session crossed the interior boundary
from room `(1,1)` at `(19.875,2,8.125)` to room `(2,1)` at `(20.125,2,8.125)` in four FFA-sized
ticks. The same six-frame window run emitted two bounded 3x3 stream events: 4,209 exact triangles
around `(1,1)`, then 3,493 around `(2,1)`.

The issue remains investigating because this is still only a traversal slice, not the standalone
game described by the proper fix. Combat, actors, progression, events, saves, complete FFA
presentation, portable AoM provisioning, and the remaining AoM maps are still absent. The default
launcher therefore continues to run the embedded oracle honestly.

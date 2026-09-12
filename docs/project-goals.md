# Project goals

## G001 — Final Fantasy Adventure rebuilt in a hand-authored three-dimensional world

Build a native remake that feels and plays like Final Fantasy Adventure in a hand-authored 3D world
with the scale, layering, and traversal impression of Adventures of Mana. The new runtime owns one
coherent game state; neither source game's runtime or AoM content drives the shipping product.

Why it matters: FFA's live room-local 2D coordinates cannot be projected into an unrelated runtime's
traversal space without breaking state and collision. Running AoM and changing its presentation
would inherit the wrong gameplay. A native FFA simulation on authored geometry preserves the
intended identity while leaving AoM as an optional offline visual reference only.

Authority split:

- During development, the FFA ROM and decompilation guide mechanics, combat, behaviours, and rules;
  the AoM ROM and offline geometry tools guide the authored world's staging, scale, and level design.
- During gameplay, the native runtime reads only the user-supplied FFA ROM for presentation assets.
  It does not execute either source runtime and does not read the AoM ROM, archive, or cache.

Success conditions:

- Movement feel, combat cadence, enemies, items, progression, dialogue, rules, sprites, tiles, and
  UI are faithful to FFA and are verified against the embedded FFA oracle where applicable.
- One deterministic native fixed-step simulation owns player, actors, combat, progression,
  traversal, and saves without executing either original runtime.
- The authored 3D world is addressable continuously, including cross-room height and connectivity,
  and is reviewed against AoM-like spatial staging without requiring AoM files at runtime.
- FFA-derived art remains recognizably Game Boy/DX in the 3D world rather than being replaced by
  AoM's presentation.
- The default launcher enters the native LÖVE2D remake; automated tests advance the same simulation
  headlessly and deterministically.
- Copyrighted inputs are supplied by the player and converted into private, versioned, gitignored
  caches. No ROM, archive, or derived game content is committed.

Constraints and non-goals:

- FFA is the gameplay, story, and presentation authority. AoM is a world-layout/geometry authority,
  not a gameplay authority.
- Exact Game Boy hardware timing is not required in the native product, but observable game feel
  must be measured rather than guessed.
- Authored geometry retains explicit ownership, bounds, and validation denominators. AoM is explicitly
  permitted to guide entirely new topology and level staging, but its runtime triangles and collision
  data are never copied into the product or loaded during gameplay.
- The existing embedded FFA path remains a development oracle, not the final product architecture.
  LÖVE2D is the sole native product host and the sole engine target for new work. The old Godot
  tree is frozen archival provenance only: it is not built, tested, extended, or used as a runtime
  or comparison product.

Contributing state items: S010, S011, S012.

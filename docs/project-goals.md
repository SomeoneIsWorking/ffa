# Project goals

## G001 — Final Fantasy Adventure rebuilt in a three-dimensional world

Build a native remake that feels and plays like Final Fantasy Adventure while using Adventures of
Mana's corresponding complete 3D world layout and heights. The new runtime owns one coherent game
state; neither source game's runtime drives the shipping product.

Why it matters: FFA's live room-local 2D coordinates cannot be projected into AoM's different
traversal space without breaking state and collision. Running AoM and changing its presentation
would inherit the wrong gameplay. A native FFA simulation on imported AoM layout preserves the
intended identity without an incompatible runtime adapter.

Success conditions:

- Movement feel, combat cadence, enemies, items, progression, dialogue, rules, sprites, tiles, and
  UI are faithful to FFA and are verified against the embedded FFA oracle where applicable.
- One deterministic native fixed-step simulation owns player, actors, combat, progression,
  traversal, and saves without executing either original runtime.
- The complete corresponding AoM world geometry and collision are imported and addressable
  continuously, including cross-room height and connectivity.
- FFA-derived art remains recognizably Game Boy/DX in the 3D world rather than being replaced by
  AoM's presentation.
- The default launcher enters the native remake; automated tests advance the same simulation
  headlessly and deterministically.
- Copyrighted inputs are supplied by the player and converted into private, versioned, gitignored
  caches. No ROM, archive, or derived game content is committed.

Constraints and non-goals:

- FFA is the gameplay, story, and presentation authority. AoM is a world-layout/geometry authority,
  not a gameplay authority.
- Exact Game Boy hardware timing is not required in the native product, but observable game feel
  must be measured rather than guessed.
- Imported geometry retains complete source identity, bounds, and validation denominators; visual
  similarity is not permission to infer or collapse topology.
- The existing embedded FFA path remains a development oracle during migration, not the final
  product architecture.

Contributing state items: S010, S011, S012.

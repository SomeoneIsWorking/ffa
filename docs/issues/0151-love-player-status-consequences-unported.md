---
id: 151
title: LÖVE does not implement the Moogle defense zero or status-driven presentation
status: resolved
symptom: A Moogle-flagged player still projects nonzero DP, the renderer has no Moogle pose family, and Dark has no palette or world response.
tags: love,status,moogle,presentation,combat
created: 2026-09-30
updated: 2026-10-04
state-items: S006,S010,S012,S017
---

## Root cause

Claims C127, C129, C130 and C133 record four source facts the LÖVE host does not yet implement:

- **Moogle defense (C127).** bank02 `$78b5-$78c5`/`$79ba-$79d1` save, zero and restore DP through
  the `$4f79-$4f8f` recompute. `love/game/player_combat.lua`'s `refresh` derives `total_dp` from
  Stamina plus helm/armor and never consults `love/game/player_status.lua`, so every damage path
  reads nonzero DP while Moogle is active.
- **Moogle presentation (C129).** bank01 `$48be-$4978` adds `$c0` for Moogle and selects bank08
  `gfxMoogle` tiles `$9c-$b3`. `love/render/player.lua`'s `pose_index` uses facing and walking phase
  only; the status-driven form offset does not exist.
- **Stone pose (C130).** The source C-bit clear is dead before the animation index is formed, so the
  correct behavior is "no change". LÖVE happens to do that by construction, but nothing asserts it.
- **Dark palette and world (C133).** OBP1 `$bf` for the player and BGP `$3f` for the background have
  no LÖVE adapter.

The equipment projection gap of issue 120 (Silver armor resistance, post-selection refresh) and the
status-window label cadence of issue 135 belong here too: they are the same "source-grounded player
status consequence" boundary, split across owners that LÖVE does not fully have.

## Required resolution

Add the status consequence projection (base DP retained, zero exposed while Moogle is active, clear
and expiry restoring the latest base), the status-driven pose selection for Moogle, and the Dark
palette/world adapters; then restore `tools/check_player_status_consequence_oracle.py` retargeted at
a `love/oracle/player_status_consequence.lua` runner. The retained guest producer covers Moogle
save/zero/re-zero/restore, four controlled input routes and 24 normal/Moogle/Stone direction-phase
sprite selections; acceptance is 29/29 cases exact with the forced-standing mutation rejected.

## Resolution (2026-10-04)

All four consequences are ported and verified at **29/29 guest cases exact** (1 defense, 4 input
route, 24 sprite selection), with 10 mutations and 14 malformed traces rejected:

1. **Moogle defense zero** — newly ported through bank02 `$4f79-$4f8f` into the DP projection
   (`moogleTempZeroDP` `$78b5-$78c5`, released by `endMoogStatusEffect` `$79ba-$79d1`). The base DP
   stays re-derived from current stats/equipment; no second persisted authority was added.
2. **Status-driven Moogle pose family** — newly ported. The sixteen-pose decode already existed;
   only the selection from bank01 `$48be-$4978` with the `$c0` form offset was missing.
3. **Stone** — now asserted rather than accidental, **with a correction to this issue's own premise**:
   `$4a29` reads `wPlayerSpecialFlags` and tests **bit 3 only** (`$4a2c bit 3, A → jr NZ, .dpad`), so
   it is MOOGLE that skips normal A/B actions and continues into d-pad movement. Stone is bit 2 and
   is never read there, so Stone does **not** suppress the action. The `$4982` C-bit clear is dead
   before final animation selection and is deliberately not implemented.
4. **Dark palette** — newly decoded and applied; see issues 0133 and 0134.

The decoded palette reaches the shipping session through `App:start_new_game` handing the simulation the
authoritative status byte (`self.simulation.status = self.player_status`), and both the sprite and the
terrain-art atlas resolve through one
`StatusPalette.resolve` rule whose `BASE` ramp is byte-identical to decoded BGP `$e4` — so a clear
status is pixel-identical to the previous release rather than merely close.

The selftest mutation-tests the render path as well as the rules: 12 of its own mutations are
rejected, including dropping either colour thread at the Diorama call, swapping the two surfaces,
ignoring the colour table in the sprite or atlas path, dropping `colors` from the sprite cache key,
forcing `dark = false`, reading the Moogle bit for Dark, dropping the `$c0` form offset and inverting
the base shade order.

Carried forward: the authored 3D mesh has no source colour number, so the Dark registers have no
literal claim on it and no lighting policy was invented (issue 0134).

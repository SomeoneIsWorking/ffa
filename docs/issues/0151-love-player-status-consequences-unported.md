---
id: 151
title: LÖVE does not implement the Moogle defense zero or status-driven presentation
status: open
symptom: A Moogle-flagged player still projects nonzero DP, the renderer has no Moogle pose family, and Dark has no palette or world response.
tags: love,status,moogle,presentation,combat
created: 2026-09-30
updated: 2026-09-30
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

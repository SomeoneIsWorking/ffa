---
id: 130
title: Native player billboard cannot present the Moogle pose family
status: resolved
symptom: The asset cache stores one south-facing base player pose and the billboard never follows live direction, walk phase, or Moogle status, so transformed players remain visually unchanged.
tags: love,player,status,moogle,assets,presentation,S016
created: 2026-08-30
updated: 2026-10-04
---

Root cause: bank01 `playerSpritesLoadPlayerSpriteTiles` computes a direction/walk animation index,
and `getModifiedPlayerState` adds `$c0` while `wPlayerSpecialFlags` bit 3 is active. The shared
`playerTileNumbers` table then selects bank-08 `gfxMoogle` tiles from the same `gfxPlayer`-relative
source range. The native decoder could read one index, but provisioning cached only direction 3/
standing and `PlayerBillboard` built one immutable texture. Proper fix: decode and validate all four
directions times standing/walking times normal/Moogle during provisioning, replace the obsolete
singleton bundle field, cache all textures in the presentation owner, select from live player/status
state, and prove positive source-range and production swap/restore cases without checking in derived
pixels.

### Resolution (2026-08-30)
Replaced the singleton `player_pose` cache field and immutable billboard texture with a complete
16-pose normal/Moogle set. The production decoder uses the source `$c0` form offset and shared
animation table, cache schema 2 validates the full set, `PlayerBillboard` selects from live
direction/walk/status state, and the real session swaps on infliction then restores on cure without
storing derived pixels in the repository.

## LÖVE product status (2026-09-30)

The status-driven Moogle pose family is not implemented in the LÖVE renderer: issue 0151.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolved by issue 0151 (2026-10-04)

The behaviour described here is ported and verified at **29/29 guest cases** (1 defense, 4 input
route, 24 sprite selection) with 10 mutations and 14 malformed traces rejected. See
`docs/issues/0151-love-player-status-consequences-unported.md` for the resolution, including the
correction that `$4a2c` tests bit 3 only — it is MOOGLE that skips normal A/B actions while Stone
does not suppress the action at all.

---
id: 128
title: Native Moogle status does not zero player defense
status: resolved
symptom: The session stores and expires the Moogle status bit, but contact and projectile damage continue using the player's equipped DP.
tags: love,player,status,moogle,defense,combat,S010,S016
created: 2026-08-30
updated: 2026-10-04
---

## Root cause

`love/game/player_status.lua` owns the Moogle flag and timer, while the session caches DP only from Stamina and
equipped helm/armor. No composition boundary applies bank02 `moogleTempZeroDP`, which saves the
current derived DP and exposes zero while Moogle is active; consequently every native enemy damage
path reads stale nonzero defense.

## Evidence target

Ground the active/clear/recompute behavior at bank02 `$78b5-$78c5`, `$79ba-$79d1`, and the
equipment refresh at `$4f79-$4f8f`. Exercise actual production infliction, equipment refresh while
active, Moogle-curing item dispatch, timer expiry, and save/load reconstruction. Defense must remain
zero for the full active interval and restore the latest authoritative equipment/stat projection.

### Resolution (2026-08-30)
Added `love/game/player_status.lua` as the cross-owner status consequence boundary. Production now
projects total DP to zero throughout Moogle while retaining the latest equipment-derived base DP,
refreshes after infliction, cure, expiry, and load, and passes real-ROM checks for infliction,
active equipment changes, snapshot reconstruction, item cure, and 480-tick expiry.

## LÖVE product status (2026-09-30)

`love/game/player_combat.lua` never consults the Moogle bit: issue 0151.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolved by issue 0151 (2026-10-04)

The behaviour described here is ported and verified at **29/29 guest cases** (1 defense, 4 input
route, 24 sprite selection) with 10 mutations and 14 malformed traces rejected. See
`docs/issues/0151-love-player-status-consequences-unported.md` for the resolution, including the
correction that `$4a2c` tests bit 3 only — it is MOOGLE that skips normal A/B actions while Stone
does not suppress the action at all.

---
id: 106
title: NPC billboard ignored OAM X-flip attributes
status: resolved
symptom: East-facing decoded NPC metasprites rendered each 8x8 tile unflipped even when the source metasprite attr carried $20
tags: love,npc,presentation,assets
created: 2026-08-30
updated: 2026-10-04
state-items: S012,S016
---

Root cause: `love/assets/npc.lua` preserved each metasprite attr, but `love/render/sprite_geometry.lua`
discarded it and always copied columns left-to-right. The source east-facing entry already reverses
tile order, so flipping the composed 16-pixel image would swap halves twice.

Resolution: `love/render/sprite_geometry.lua` now applies attr `$20` within each decoded 8×8 tile while preserving
table order. An asymmetric synthetic ROM fixture runs through production actor decoding and
billboard texture creation and distinguishes correct per-tile flip from unchanged pixels and
whole-image flip.

## LÖVE product status (2026-09-30)

`love/render/sprite_geometry.lua` has no per-tile OAM `$20` X-flip path with a focused asymmetric fixture.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — with a correction: the NPC was never broken, the player was

The NPC path already worked. `love/assets/npc.lua`'s `Npc.decode_pose` returned the guest's OAM
attributes byte as `pose.attr`, and `love/render/sprite_geometry.lua` already applied bit 5 per tile
(`has_x_flip(pose.attr)`, `x = flip_x and 7 - source_x or source_x`). Verified against the ROM: the
Rabbite (`NPC $11`) east row is `attr = $30` **with its destination tiles reversed** (`$52,$50` rather
than `$50,$52`) — the double-swap case this issue names — and the per-tile flip handles it.

**The live defect was the player.** `love/assets/player.lua`'s `Player.decode_pose` read that same byte
into `attr_left` *and* a duplicate `attr_right` — both from the same offset, the second a misnomer copy —
and never surfaced it as `pose.attr`. `SpriteGeometry.build` therefore read `nil`, and **the
east-facing player billboard was never mirrored**, even though `playerMetaspriteTable` at `01:$4752`
gives the east row `$20` and west/north/south `$00`.

Provenance: `third_party/FFA-Disassembly/src/data/npc/metasprites.asm` documents entries as
`[attr, tile1, tile2]`; bank00 `setFrameForObject $0828` selects the row by direction bit
(0→east A=0, 1→west, 2→north, else 3) then `sla E ×2; add A,E` indexes a 3-byte entry, and
`setMetaspriteForObject $088a` reads entry byte 0 into C at `$0894/$0899` and stores C into **both**
sprite attribute bytes of the shadow OAM at `$08a3`/`$08a9`. So that byte *is* the OAM attributes
field and bit 5 (`$20`) is the X flip.

Fixed by decoding the byte once into `pose.attr` — the same field `Npc.decode_pose` uses — and deleting
the duplicate. No change was needed in `sprite_geometry`, `sprite_gpu` or the NPC modules: one flip
rule, one owner.

Evidence: dropping `pose.attr` to `0` fails `love/game/oam_flip_and_projection_selftest.lua` at line
537 with "the east-facing player pose carries attributes 0, which claim no X flip"; restoring it passes.
Twelve further mutations are rejected, including geometry ignoring bit 5, geometry reading bit 6, a
whole-image mirror instead of a per-tile one, and the NPC's `attr` being dropped.

**Carried forward, not guessed at:** whether the player's east-facing billboard is *also* missing its
tile-order swap. `Player.decode_pose` returns all four tiles from `playerTileNumbers` (`01:$475e`) and
`SpriteGeometry` lays them out 2×2, while the guest's player object uses two OAM entries
(`playerMetaspriteTable`'s tile1/tile2, both in VRAM `$00-$03`). The metasprite's `tile_left`/`tile_right`
are decoded but unused. That is a player-art composition question, not a flip question.

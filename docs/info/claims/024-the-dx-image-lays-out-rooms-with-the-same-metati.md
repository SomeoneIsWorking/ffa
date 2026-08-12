---
id: C024
kind: claim
status: holds
created: 2026-08-11
tags: dx,maps,authoring
depends: tools/coverage.py, tools/extract/ffa_rom.py#decode_template_room
reconfirmed: 2026-08-12
verified_at: 2026-08-12 08:39:46
---

## Claim

The DX image lays out rooms with the same metatile INDICES as the base ROM, so authoring keyed by index transfers between the two

## Evidence

tools/coverage.py decodes every harvested room from the BASE ROM and compares it with what the running game loaded: 49 of 52 room-visits are byte-identical across 80 cells, and 50 of those visits were on the DX image. The 3 that differ are overlay cells (two are the south door pair (4,7)+(5,7)), not a DX difference — the same cells are rewritten after loading on either image. Map $0d room (0,5) was checked directly: 80/80 identical between the DX harvest and the base decode. The DX patch does edit metatile TABLES in bank 08 (what a metatile is made of), which is a different thing from the room streams' indices.

### Qualified 2026-08-12 — one COUNTEREXAMPLE, on a non-gameplay map

Map `$07` room (1,1) does NOT lay out identically: the DX patch relocates that room's stream to
bank `$18` (absent from the base ROM) and edits three cells, so base gives `$13` where DX gives
`$02`/`$01`/`$04` (issue #47). Map `$07` is the MINIMAP, not walkable terrain, and no authoring is
keyed to it — so the claim holds where it is used and is now known not to be universal. Anything
that assumes index-parity across images must say which maps it covers.

## What would falsify it

a harvested DX room whose 80 indices differ from the base ROM decode in a cell that is not an overlay cell — tools/coverage.py --check reports exactly this, so walking new rooms on DX keeps testing it

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12. tools/coverage.py had to be repaired first — it crashed with a ValueError on harvest rows carrying 'tiles | colours' with no palette column, so this claim's gate could not run at all; the parser now tells the two shapes apart by token shape rather than position. With it running: 9 of 10 room(s) walked on BOTH images loaded identical metatile indices, and 58 of 62 rooms agree with the ROM exactly. All 4 exceptions are understood and none contradicts this claim: map $04 (4,0) and map $06 (3,1) are the entry-direction door cells (claim C047, and they differ from the ROM decode, not between images), map $01 (4,7) cell (9,5) is on the known-divergences list, and map $07 (1,1) is issue #47 and was walked only on the base image.

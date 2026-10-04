---
id: 24
title: Wander cannot escape confined interiors; DX room coverage is 1
status: open
symptom: Six seeded 60k-frame wanders from a DX gameplay save all stayed in map $04 room (4,1); the player moves freely but never finds the exit
tags: harvest,coverage
created: 2026-08-06
updated: 2026-08-06
---

The lawnmower sweep works in open areas (it found 15 rooms across six maps on the base ROM) but not in small interiors, where the exit is a single tile and the sweep never lines up with it.

Consequence: only ONE DX room has been harvested with palette data, so the per-metatile colour table covers one room of one map. The join itself is verified there (15/15 metatiles, 0 conflicts); the COVERAGE is what is missing.

Ideas not yet tried: seed the wander from several different save states rather than one; drive toward the room edge nearest an unexplored neighbour using wRoomX/wRoomY; or read the room script table, which names the exits.

## Partial resolution (2026-10-04) — different root cause; the issue stays open

The palette decode was **not** this issue's cause. Its cause is the **harvest driver**: `--wander` never
leaves confined interiors. It does not fall out of the DX colour fix, so this issue is **not** resolved.

Its "coverage is 1" figure is already stale: `tests/fixtures/harvest-dx.txt` holds **13 DX rooms with
per-cell palettes over 7 maps** (`$00 $01 $02 $04 $0d $0e $0f`), 1040 cells. The real remaining gap is
narrower than the issue states: the **palette block** needs no visit at all (1094 of 1100 answered from the
ROM), but the per-**metatile** colour join still wants a visit, because attributes are rewritten after
display. The oracle for that join is the harvest, **not** VRAM — on room `$08 (4,4)` VRAM reproduces 218
differing cells where the ROM-side page reproduces 0.

So the two remaining pieces are: fix `--wander` so it escapes confined interiors, and add a per-metatile
harvest fixture. Neither is a palette problem.

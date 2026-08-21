---
id: 52
title: Town houses are flat-topped boxes with the facade painted on the roof
status: fixed
symptom: In map $0e the houses render as cuboids whose TOP face carries the wall art — so a roof has windows and a door lintel lying flat on it, seen from above.
tags: hd2d,render,paint,town
created: 2026-08-12
updated: 2026-08-20
---

## The defect

`paint=tile` colours every face of a voxel column — top and sides alike — from the metatile pixel
above it. For a floor or a cliff top that is right: the ROM's picture IS the view from above. For
a WALL tile it is not. `$70`/`$71`/`$72` and friends are drawn as a facade in elevation, so
standing them up puts an elevation on a horizontal surface. Screenshot:
`scratch/screenshots/weave/tw-0e-1-5.png` — a street of houses with windows on their roofs.

The same mechanism gives tall cliffs and castle towers their vertical striping, where it is much
less objectionable because a smeared rock pixel reads as rock striation.

## What the thing is supposed to be

Adventures of Mana, Square's own 3D remake of this game, draws these houses with a **pitched
roof** in a different material from the walls (claim C057). So this is not a case where the
top-down art is silent about the third dimension and any answer is a fabrication — the object
genuinely has a roof, and the port is drawing the wrong thing.

**That does NOT license copying anything from the remake.** It is a reference for what a thing is
meant to be, never a source of pixels or geometry; see C057's standing rule.

## RESOLVED, and it was never a design decision

The premise below — that a roof is "a picture the Game Boy tile does not contain" — was WRONG, and
checking it took one query. `$60`, `$61` and `$62` are the roof: olive shingle courses with a
ridge, drawn from above, and **45% of the 285 facade cells in the town maps have one directly
north of them** ($60 24.6%, $62 20.4%). A house in this tileset is roof cells on top of facade
cells, exactly the two-cell arrangement as the bed's `$0f`/`$1f` and the urn's `$0c`/`$1c`.

All three were authored `model=bush floor=$00`. **315 cells of roof were being drawn as
shrubbery**, and in the street render (map $0e (1,5)) I looked straight at them and wrote "the
bushes in the middle look like a row of domes — fine". The same failure as the flame `$16`: read
the authored comment, not the picture.

Now `voxel h=1.15 raise=0,1,2,3`, the same height as the facade, so a building is a box whose
north face carries roof art and whose south face carries the facade. Nothing invented, no new
key, no model. Verified on map $0e (1,5).

`$5c` was investigated first as the candidate roof texture and is NOT one: it has wall
passability (`attr_a=$00 attr_b=$04`, the same as `$70`) and tiles into large contiguous blocks —
198 of its 311 cells have another `$5c` both north and south. It is a big structure's own roof
SURFACE, which is why map $0e (4,2) is a whole room of it.

2026-08-13 correction: the old generic `voxel h=... raise=...` treatment was not right visually.
In the DX room it made a wide, striped vertical mass from a top-down awning picture. `$5c` is now
vanilla-flat until a particular roof has its own hand-authored model; a generic extrusion is not a
valid substitute for that model.

The same DX render exposed the related border case: opaque town `$30` cells became five tall black
blocks across the foreground. Those and the other opaque placeholder cells are vanilla-flat now.
`$70`/`$71`/`$72` remain the original facade artwork as camera-facing panels, so windows remain
windows rather than becoming a texture on a cuboid. This is a placement decision, not a claim that
the game supplied a full house mesh.

## What is left, and it IS a judgement

Where a building runs past the room edge its roof row is in the next room, so the top face of the
remaining facade cells still shows the facade. A box cannot fix that; a pitched `house` model with
`group=` spanning the building could. Adventures of Mana draws these with pitched roofs (C057),
so that is what the thing is meant to be — but it is a bigger change than this issue needed, and
the flat roof with the ROM's own roof art is honest as it stands.

## Why it was thought to be open

Fixing it means giving a wall cell a roof the Game Boy tile does not contain a picture of, which
is the fabrication the whole placement design was built to avoid — `shapes.txt`'s own header says
an earlier version painted invented vertical faces and that every knob for choosing which
fabrication to use "was a way of choosing how to lie".

The options, none of which is obviously right:

* a `roof=` key naming a metatile whose picture goes on the top face, the way `floor=` already
  names one for the ground. Nothing invented — but only works where the tileset HAS a roof tile,
  and `$5c` (the banded awning, 311 cells) may be exactly that.
* a woven `house` model with a pitched roof and `group=`, surfaced by `paint=tile` so the facade
  lands on the slopes. Closest to the remake; needs the group to span a whole building.
* leave it. The artefact is confined to buildings and the convention is at least uniform.

This is a design decision about the port's rules, not a bug with one correct fix, so it waits for
the user rather than being quietly resolved.

### Note (2026-08-20)
2026-08-20 correction: C057 was falsified. The user explicitly allowed reading AoM world geometry, so the statement that 'reference only, never geometry' was a user constraint was invented. The repo still must not commit copyrighted AoM assets. The pitched-roof observation remains an observation, not validation of any authored model.

### Note (2026-08-21)

The user changed the direction again: AoM world geometry is now reference-only. Measuring stable
bounds and proportions is wanted so the manual FFA voxels match, but importing meshes, generating a
runtime geometry cache from AoM, or adding an AoM runtime dependency is not. This supersedes the
2026-08-20 implementation permission without making the older historical correction false.

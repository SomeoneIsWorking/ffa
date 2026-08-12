---
id: 52
title: Town houses are flat-topped boxes with the facade painted on the roof
status: open
symptom: In map $0e the houses render as cuboids whose TOP face carries the wall art — so a roof has windows and a door lintel lying flat on it, seen from above.
tags: hd2d,render,paint,town,unsettled
created: 2026-08-12
updated: 2026-08-12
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

## Why it is still open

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

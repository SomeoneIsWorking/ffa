---
id: 33
title: Diorama looked like flat cardboard: streaked walls, floating characters, everything one height
status: resolved
symptom: The 3D room read as a cardboard model: vertical faces covered in meaningless diagonal streaks, characters with no connection to the floor, and a table standing as tall as the wall behind it
tags: render,lighting
created: 2026-08-07
updated: 2026-08-07
---

Correct data (issue #32) but bad rendering. Four causes:

## Side faces were painted with top-down artwork

A Game Boy metatile is drawn from ABOVE — it has no vertical face to sample. Extruding its 2x2
tile art down the sides produced meaningless diagonal streaks across the bottom third of every
frame, which was the single worst-looking thing in the picture.

Sides are now a flat gradient between the cell palette's two darkest colours, deepening toward the
base. That keeps each material's own hue (purple rock stays purple, grey stone stays grey) without
inventing artwork the ROM does not contain.

## No ambient occlusion

Every surface was lit identically, so nothing cast anything and the room read flat. Each top-face
quadrant now takes occlusion from the three neighbours it touches; cells outside the room count as
raised so the room's own edge darkens instead of ending in mid-air.

## Characters had no contact shadow

A billboard with nothing under it floats. Each visible OAM entry now gets a blended elliptical
shadow on the floor, all of them drawn before any character so the blend is not blocked by a
character already in the depth buffer.

The first attempt rendered as a PALE patch, not a dark one: the blend wrote the shadow's 0.42 alpha
into the target, which is read back straight into a PNG. Alpha now keeps the destination's 1.0
(src ZERO / dst ONE) while colour blends normally.

## One height for everything blocked

See claim C021 — the ROM's air mask separates low obstacles from tall ones, and the renderer now
uses it. This is what stops a table standing as tall as the wall behind it.

Also: camera pulled in from 17.5 to 15.4, and the base skirt shortened, so less of the frame is
empty background.

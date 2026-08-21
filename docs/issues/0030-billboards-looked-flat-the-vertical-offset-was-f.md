---
id: 30
title: Billboards were world-vertical but visibly foreshortened by camera pitch
status: resolved
symptom: Sprites in the diorama appeared to lie flat on the floor rather than stand upright
tags: render,method
created: 2026-08-06
updated: 2026-08-21
---

The first investigation proved that the quad had its requested world-space height: multiplying the
height by four multiplied its rendered extent by four. That ruled out a missing/zero vertical
offset, but the conclusion that the billboard was visually correct was too broad.

The shipping vertex shader used camera-right for horizontal offsets and world `+Y` for vertical
offsets. That makes a physically vertical card, but the normal 52-degree camera looks steeply down
that axis. Projection foreshortens the sprite until it reads as a card laid into the terrain. The
problem becomes obvious by rendering the same saved room at pitch 20 and pitch 52: the former looks
upright, the latter squat and tilted, even though both contain the same world-height quad.

The intended HD-2D contract is **screen-upright artwork with feet anchored in the world**, not a
world-vertical plane. `sprite.vert` now offsets along the resolved camera-right and camera-up axes.
The foot position remains the entity's world position, contact shadows remain on the terrain, and
the full sprite height faces the viewer at every pitch. The before/after evidence is
`scratch/screenshots/upright-{current,fixed}.png`; the camera-basis test proves its up axis is unit
length and perpendicular to the view at the shipping pitch.

The original diagnostic remains useful: it correctly ruled out a zero height. It did not determine
which coordinate frame the height needed to use.

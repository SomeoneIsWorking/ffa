---
id: 83
title: Vita-derived geometry entered the product instead of remaining a reference
status: resolved
symptom: Runtime room (7,4) draws a giant dark cliff with the pink enemy on top while the player is far below
tags: terrain,aom,vita,actors,camera,projection
created: 2026-08-27
updated: 2026-08-27
state_items: S005
---

The user screenshot and deterministic replay of `session-20260827-011053.log` reproduce map `$00`
room `(7,4)`. The immediate visual split came from placing actors on FFA contour terrain while the
camera sampled a neutral Vita SMDL stream. The deeper cause is the ownership violation: Vita may
only visually falsify or guide comparison, not supply geometry, collision, materials, or heights to
the product. Remove the private runtime mesh/cache path, make `SceneAssets` load only FFA-derived
and independently authored inputs, and verify a real FFA-textured render.

### Resolution (2026-08-27)
Removed the Vita SMDL runtime loader, mesh cache, active-room selection, and camera sampling. SceneAssets now accepts only committed FFA assets plus data/generated/ffa-terrain, which the default launcher regenerates from the player's FFA ROM; the Vita generator refuses that root. Deterministic replay loads 19 FFA terrain chunks and no Vita input.

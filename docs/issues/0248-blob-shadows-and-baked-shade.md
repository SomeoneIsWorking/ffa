---
id: 248
title: Shadows were soft blobs and squares, not the shapes of things
status: fixed
created: 2026-12-24
state_items: S005
---

# 0248: Shadows were soft blobs and squares, not the shapes of things

The user, on the blocky shade beside the waterfall below map `$00` room (7,5): "What casts this shadow? And shadows need more work, you should
add real shadows to almost everything instead of blob shadows." The bank across the river cast it, but its shade was baked into the ground four
squares to a cell; trees darkened a round spot at their foot, and people stood on a soft oval.

- Every frame, all that stands is drawn once more as the sun sees it (`love/render/sun_shadow.lua`), and land, water and figures ask that map
  what the sun reaches. Cliffs, trees, houses, bridges, vines, furniture, people, monsters and bosses cast their own outline, on each other too;
  trees in the wind and falling trees move theirs. A shadow's edge is cut in FFA's pixels.
- A figure is a flat sheet facing the camera, so for the sun it is turned to face the sun and given its true height. A jumper's shadow leaves its feet.
- Faces turned from the sun are dark. The walls the camera never sees are not built, so the sun gets curtains there
  (`love/render/stage_curtains.lua`), or it would shine in under every ledge.
- Rooms have a higher, weaker light, so the west wall shades only a strip of floor.
- What stays baked: the dark in corners, lamps' glow, the depth of a chasm.
- Cost, measured on shown frames at 1280x720: 3.8 ms a frame with shadows, 2.8 ms without. Only land that can shade what the frame shows is drawn.
- The menu's "Shadows" switches them off.

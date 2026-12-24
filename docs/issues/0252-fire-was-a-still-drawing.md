---
id: 252
title: Every fire was a still drawing
status: fixed
created: 2026-12-24
state_items: S005
---

# 0252: Every fire was a still drawing

The flames of braziers, wall torches, hearths, candles, lanterns and idols were flat pointed shapes that never moved. The user asked
for real fire, with the drawn flames kept as another design.

`love/render/stage_fire.lua` burns every one of them: a sheet per flame, its shape made anew each moment from climbing noise, with
sparks and a wavering glow, and its depth written so that whoever stands behind it is hidden. A small flame burns quietly, a large one
tears. In the Game Boy's shades it keeps to the four. The drawn ones are the options
menu's "Fire: Drawn" (setting `drawn_fire`).

A hearth has a fire of its own (`love/render/stage_hearth_fire.lua`), after flat sheets before and behind its logs were disliked: the
user wanted 3D fire that covers the logs and lights them. Each point of the picture follows the line of sight through a cloud of
heat to three round logs, whose bark is lit by the flames next to it, with embers in its cracks and a sooty brick hearth behind.
In the Game Boy's four shades it reads less well than in colour.

The light a fire throws on the room is still baked and steady; only the glow about the flame wavers.

`tools/capture_scene.py --moments N` lays N pictures of a scene, 1/30 s apart, on one sheet, for what moves;
`--fire drawn` shows the other design.

---
id: 282
title: A blow made leaning on a wall missed the wall by a pixel
status: fixed
created: 2026-12-25
state_items: S017
---

# 0282: A blow made leaning on a wall missed the wall by a pixel

The story replay stopped at 09 (1,0): the wall there did not give way. Our player comes nearer to a wall than FFA's 8px grid lets one,
so a weapon's records began past the tile they should strike. `love/app/attack_effects.lua` reckons such a blow from the last grid place
before the wall; the chain keeps its own reach, a spell its own start (Ice has to
fly over a tree the hero stands against: without that the replay stopped again, at 02 (0,6)), and the weapon is still drawn at the player.

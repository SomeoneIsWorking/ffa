---
id: 166
title: FFA collision classes beyond land have no authored-cell mapping
status: open
symptom: Air (mode 3) and water (mode 5) actors ask the same authored ground as land actors, so a flyer is kept off authored water and a swimmer cannot reach it; the tile gameplay bits (attack-tile classes, vines, spikes, conveyors, tile scripts) have no authored cell to live on.
tags: love,world,npc,collision,S005,S010
created: 2026-10-09
updated: 2026-12-24
state-items: S005, S010
---

## Context

Issue 0164 made the authored world (`love/world/walkability.lua`) the only walkability authority.
`love/game/object_collision_mode.lua` keeps three verdicts from checkTileCollision (bank00
`$190f`): mode 0 is free, modes 6 and 7 always block, and modes 1-5 ask the authored ground. The
guest's modes 2-5 test other attribute bits: `$100`, `$400` (air), `$200`, and `$c0` (water).

## Reproduction

Map-$00 activations use mode 3 for types `$60`, `$21`, `$44` and `$14` (14 spawn columns), and
mode 5 for type `$5e` in room (4,5). With the authored world, `Placement:allow` and
`NpcMotion.dispatch` give these the land answer: AoM water and blocked cells refuse them.

## Proper fix

Author a per-cell surface class beside the `x` marker (water, and whatever AoM provides for air
passage), drafted from AoM's collision masks by `tools/aom_cell_classes.py`. Then map each guest
mode onto that class in `object_collision_mode.lua`. The gameplay bits (`$08` door path, `$800`
vine, `$3000`/`$4000` spikes and conveyors, `$8000` tile script) need the same treatment once their
owners are ported; the bit table is in issue 0164. The attack-tile class needs no authored mapping:
it is read from the live FFA tile, whose gate closes the authored cell until an attack clears it
(`love/game/room_tile_mutation.lua`, `love/game/attack_tile.lua`).

2026-12-24: modes 3 and 5 are mapped for creatures (issue 0212). They read FFA's live tiles where a hand-designed stage lies;
modes 2 and 4 have no creature. The gameplay bits are read from the live tiles by their own owners. Projectiles still ask
the ground alone.

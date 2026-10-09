---
id: 164
title: Actors move on FFA tile collision, not the authored world
status: open
symptom: Where an authored room's walkability (now drafted from AoM's collision) differs from FFA's land bits, NPCs and spawns follow FFA's tiles, so an enemy can pass through an authored wall or be kept off authored open floor.
tags: love,world,npc,collision,S005,S010
created: 2026-10-08
updated: 2026-10-09
state-items: S005, S010
---

## Context

The world's walkability and heights are AoM's (G001: AoM is the world-layout authority), drafted per
room by the AoM reference instrument. The player navigates the authored terrain. Actor motion and
spawn placement still query FFA's tile collision through `love/game/map00_tile_collision.lua`
(`object_allows`, spawn placement in `love/game/room_spawn_placement.lua`), so the two disagree
wherever AoM restaged FFA's layout.

## Proper fix

Give actors the same world query the player uses: movement, spawn-tile acceptance and script tile
mutations that affect walkability resolve against the authored world. FFA's per-tile collision
classes keep their gameplay meanings (water, damage floors, doors) through a mapping onto authored
cells, not as a second walkability authority.

## Measure first

The drafter reports per-room agreement between AoM walkability and FFA land; that count is the size
of this issue. Over the 61 authored rooms, all AoM drafts (issue 0161): 1188 of 4880 cells (24%)
disagree, 987 walkable only in AoM and 201 only in FFA.

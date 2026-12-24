---
id: 237
title: Some spots of ground lie hidden behind high rock
status: open
symptom: On a few paths north of steep rock only the hero's outline shows, and a creature there is not seen at all.
tags: love,stage,design,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

Rock south of a walk has to stay under 1.6 levels a cell (docs/plans/0188-hand-designed-3d-map.md); in these places it rises faster. Found
by playing by hand (the coast path at room (3,0)), then listed for the whole world from the stages themselves: map, area, FFA's picture
cell, the stage's row, rows hidden and what hides them. Peaks, houses and battlements are not counted.

## Fixed so far

In the overworld's green lands (41 of the 58 spots) the rock right behind the path is a step or two lower, and
`love/render/stage_crag.lua` limits a peak from the level of the path, not of the rock it stands on.

## Left

The great peak over the desert's western edge is meant to tower, and in the towns and caves a wall or pier stands where FFA has one; there
the outline has to do.

- 00 desert (61,2) z6 hid 2.0 by north-peak
- 00 desert (62,5) z9 hid 2.0 by north-peak
- 00 desert (71,17) z21 hid 1.0 by shoulder
- 00 desert (71,18) z22 hid 2.0 by shoulder
- 00 desert (98,22) z26 hid 1.1 by north-ledge
- 0E chasm-ledge (57,52) z52 hid 1.1 by chasm-wall
- 0E jadd-street (12,46) z46 hid 0.9 by jadd-pier
- 0E jadd-street (15,46) z46 hid 0.9 by jadd-pier
- 0E lich-grass (38,35) z35 hid 2.0 by lich-wall
- 0E lich-grass (38,36) z36 hid 3.0 by lich-wall
- 0E wendel-lawn (14,62) z62 hid 0.7 by wendel-pier
- 0E wendel-lawn (17,62) z62 hid 0.7 by wendel-pier
- 0F drains-lower (2,34) z35 hid 0.8 by drains-wall
- 0F mana-wood-ground (77,6) z6 hid 1.2 by mana-wood-high-ruin
- 0F mana-wood-ground (78,6) z6 hid 1.2 by mana-wood-high-ruin
- 0F mana-wood-ground (72,7) z7 hid 1.2 by mana-wood-high-ruin
- 0F mana-wood-ground (73,7) z7 hid 1.2 by mana-wood-high-ruin

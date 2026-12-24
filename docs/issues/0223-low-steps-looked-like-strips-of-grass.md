---
id: 223
title: Ground that rose in half steps looked like loose strips of grass
status: fixed
symptom: On the north-eastern island and the southern beach the grass lay in narrow terraces, one cell each. The user asked whether they were stairs.
tags: love,world,render,stage,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

FFA draws that ground flat, but joins places that stand at different heights (issue 0214). The difference had been spread over cells half a
level apart, each a flat block of its own. The fir wood also stood on banks half a level high for no reason but looks.

## Fix

The user's rule: no difference in height where none is needed, an even slope where one is, and stairs only where FFA has stairs.

- `love/world/stage_slopes.lua`: walked grounds half a level apart or less meet at one height in their corners, over the edges of the round
  overworld too. The walk still counts in levels; the hero, plants, stones and shadows lie on the slope.
- The wood's banks are level with its lanes.

## Test

`love/world/stage_slopes_selftest.lua`: no join between two such grounds is a step, on any map.

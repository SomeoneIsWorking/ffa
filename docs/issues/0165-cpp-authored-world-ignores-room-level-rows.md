---
id: 165
title: The C++ authored world ignores room level-rows
status: open
symptom: On the AoM-drafted terrain the C++ native world puts the spawn at floor 0 instead of level 3, because AuthoredWorldGeometry::floor_below takes floors only from supports, climbs or a base of 0.
tags: cpp,world,oracle,S005
created: 2026-10-09
updated: 2026-10-09
state-items: S005
---

## Cause

`AuthoredWorldGeometry::floor_below` never reads a room's `level-row` grid. While map $00 carried
hand-authored supports the spawn's floor came from a support, which hid the gap; the AoM re-draft
removed every support and `00-map.terrain` with them.

## Proper fix

Give the C++ authored world the same per-cell floor rule as `love/world/terrain.lua`, through one
shared definition of the terrain grammar. The C++ path is a development oracle, not the product
(G001), so this is behind the LÖVE work.

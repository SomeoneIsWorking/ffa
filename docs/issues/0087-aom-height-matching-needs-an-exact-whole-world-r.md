---
id: 87
title: AoM height matching needs an exact whole-world room correspondence
status: resolved
symptom: A visually similar AoM structure could be compared to the wrong FFA area, so height tuning would encode the wrong place
tags: terrain,aom,geometry,height,instruments
state_items: S005
created: 2026-08-28
updated: 2026-08-28
---

The old single-room comparator selected only M0000_07_04 and omitted the two rooms south of it. The correction is not an island special case: map_world_correspondence.py now accepts only the evidenced FFA map $00 (x,y) to AoM M0000_xx_yy mapping, clips each AoM room state to its named cell before selection, and maps 256/256 canonical rooms. measure_aom_height_reference.py uses that same ownership boundary, resolves all 15 FFA plateau components, and verifies the 14 elevated authored heights against their mapped medians. Runtime reads the authored FFA plateau table and never opens AoM assets.

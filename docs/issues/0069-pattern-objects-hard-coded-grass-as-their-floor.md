---
id: 69
title: Pattern objects hard-coded grass as their floor
status: resolved
symptom: Connected-world construction emits one `floor=$00` warning per object in outdoor rooms that contain paths/courtyards but no grass tile `$00`.
tags: patterns,warnings,terrain,art
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

Reusable tree/bush/barrel/fence/cliff-shadow patterns treated metatile $00 as a universal outdoor floor. Outdoor rooms also use other classified walkable ground such as $24, so the requested borrowing source did not exist.

## Resolution

Pattern synthesis selects the nearest real walkable-ground metatile, preferring the same authored terrace level. The castle exact scene also lists its 28 deliberately flat courtyard cells, making all 80 cells explicit. The headless connected-world crossing render now emits zero world warnings.

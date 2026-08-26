---
id: 82
title: Full-world geometry comparison was confounded by room ownership and camera fit
status: resolved
symptom: Room-sized FFA/AoM screenshots looked close or different depending on which filename cell and camera was chosen
tags: terrain,aom,vita,geometry,world-map,instrument
created: 2026-08-26
updated: 2026-08-27
state_items: S005
---

The local comparison selected AoM meshes by filename even though authored geometry crosses those cells, and independently auto-fit an orthographic AoM view against a perspective radius-two FFA render. Establish one full-world registration, decode every intersecting mesh before clipping, use one projection, and determine whether the FFA-only contour result actually reconstructs the complete height field.

### Resolution (2026-08-26)
The root causes were independent camera fits, filename-based AoM ownership, a disproven +8-cell local offset, and an FFA-only flood-fill that collapses passably connected terraces into the base. Complete M0000 decoding proves a 16x17 Vita grid registered at AoM/30 with identity X/Z and the appended south row cropped. geometry_preview and compare_world_geometry now reuse one View; render_aom_connected_map decodes all 272 meshes before clipping. The full private generator retains 144,298 registered collision voxels (three exact FFA rooms remain overrides), the runtime validated 15,972 supports into 229 room views, and the combined verification gate passed.

The later runtime experiments do not change this comparison result. AoM's room harness proved room
`(7,4)` draws only `M0000_07_04`; merged and mosaicked variants therefore remain invalid AoM
oracles. Vita is reference-only and cannot supply shipping geometry, so the private SMDL runtime
experiment was removed rather than promoted into this issue's resolution.

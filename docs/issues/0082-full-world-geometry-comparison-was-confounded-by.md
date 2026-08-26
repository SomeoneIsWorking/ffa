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

### Reopened (2026-08-27)
User runtime screenshot falsified the resolved state: the private floor cache closes sampled collision/visual floors into support boxes, inventing giant visible walls. Shared-view registration remains valid, but runtime full-world geometry is unresolved until the SMDL triangle mesh itself is preserved.

### Resolution (2026-08-27)
Resolved the runtime confound rather than fitting the bad image. AoM's room harness proved room (7,4) loads only M0000_07_04 and places the player at Y=330; merging every spatially intersecting SMDL also drew M0000_07_03's mutually exclusive Y=1020 plateau. The private cache now retains 256/256 separate map-00 room streams, validates map/room identity and triangle fields in C++, selects only the active room, and samples that mesh for camera height. The real SDL_GPU render reproduces the AoM U-shaped silhouette; merged and mosaicked variants visibly reproduce the rejected columns/plane. Materials/UVs and traversal-height integration remain explicit S005 gaps, not part of this resolved ownership bug.

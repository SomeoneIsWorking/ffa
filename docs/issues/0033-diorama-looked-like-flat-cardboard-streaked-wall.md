---
id: 33
title: Diorama looked like flat cardboard: streaked walls, floating characters, everything one height
status: resolved
symptom: The 3D room read as a cardboard model: vertical faces covered in meaningless diagonal streaks, characters with no connection to the floor, and a table standing as tall as the wall behind it
tags: render,lighting
created: 2026-08-07
updated: 2026-08-21
---

The original write-up described the retired automated extrusion path (including derived obstacle
heights and invented side gradients). None of that is shipping. Geometry is now exact per-room
authoring and named voxel models; leaving the old explanation here made the current renderer sound
procedural again.

The current flat-cardboard causes were different:

- All lighting controls defaulted to zero, so the shipping launcher selected the verification view.
- Lambert face shading and baked local occlusion existed, but geometry cast no shadow onto other
  geometry. The only shadow was the character contact ellipse.
- The first real depth-map implementation sampled receiver Y mirrored and made a projection-sized
  diagonal false shadow; issue #61 records that GPU failure and its falsifier.

The shipping `Look` now enables restrained directional face shaping, local authored-geometry
occlusion, light fog, character contact grounding, and a 1024×1024 directional depth map. One
`LightingFrame` owns both the normalized surface-to-light vector and the light view-projection, so
shading and cast shadows cannot disagree about where the sun is. Terrain and voxel models both cast
and receive through one shared PCF lookup. `--fx none` remains the explicitly named raw verification
view, and RmlUi exposes cast-shadow strength separately from the character contact-shadow toggle.

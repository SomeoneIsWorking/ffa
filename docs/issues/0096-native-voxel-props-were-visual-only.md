---
id: 96
title: Native voxel props were visual-only
status: resolved
symptom: The Godot native player and NPC floor query allowed actors to walk through hand-authored trees, boulders, crystals, and other voxel landmarks
tags: native-game,world,voxel,collision
created: 2026-08-29
updated: 2026-08-29
state-items: S015,S016
---

Root cause: `authored_voxel_props.gd` emitted exposed-face meshes, but the native session still passed `world.floor_for_step` directly to player and NPC owners. The prop occupancy was therefore not part of the movement boundary.

Resolution: `authored_voxel_prop_collision.gd` reads the same checked-in placement document and bounded `.vox` occupancy, converts it with the shared 1/16 axis convention, and indexes solid horizontal footprints. The native session composes a wrapper floor query that first resolves authored terrain and then rejects a step whose feet column intersects a prop voxel. Rendering remains a separate owner; vertical clearance and prop interaction are still unimplemented.

---
id: 94
title: Godot native world had no volumetric authored landmarks
status: resolved
symptom: the native Godot and editor scenes rendered terrain surfaces but did not present the checked-in voxel models
state_items: S015,S016
tags: world,voxel,godot,props
created: 2026-08-29
updated: 2026-08-29
---

## Root cause


## What was tried / dead ends


## Resolution

### Resolution (2026-08-29)
The Godot scenes had no owner for the existing hand-authored MagicaVoxel models. Added a bounded SIZE/XYZI/RGBA parser, an explicit native-props placement source, and a shared exposed-face renderer in both editor and native scenes. Prop collision and interaction remain intentionally unimplemented and are recorded in project state.

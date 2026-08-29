---
id: 97
title: Godot authored world ended at the initial 22-room region
status: resolved
symptom: The native Godot world stopped at the first hand-authored map-$00 neighborhood even though the authoring format and topology loader already supported additional connected room sources
tags: godot,world,voxel,authoring
created: 2026-08-29
updated: 2026-08-29
state-items: S015,S016
---

Root cause: the checked-in room source set covered only the original twelve-room support neighborhood plus ten surrounding room views. The editor and runtime could inspect those sources, but there were no authored documents at the west, north, east, or south boundary cells to continue the walkable region. Extending the world through a generator or by reading AoM at runtime would violate the native-world boundary.

Resolution: added explicit 8×10 room documents on the shared 1/16 voxel lattice: western ridge and switchback rooms, northern cloud shelves, eastern groves, southern meadows, and the east castle approach. The current set extends the region to 48 rooms and 3,764 room-owned floor cells with 21 authored climb records. The topology self-test requires the exact room key set, a connected walkable census, and parsed authored climb records; navigation rejects unlinked height changes. No AoM or DX input is used by the editor or native session; the full 1,100-room authored target, climb editing, and progression events remain open.

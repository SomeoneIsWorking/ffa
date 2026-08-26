---
id: C093
kind: claim
status: holds
created: 2026-08-26
tags: terrain,authoring,aom
depends: tools/generate_world_terrain.py#exact_topology_rooms, tools/terrain_topology.py#exclude_rooms, tests/room_patterns_tests.cpp
---

## Claim

Complete eight-row FFA room topologies replace AoM collision rather than blending incompatible room plans

## Evidence

The real generator removed 446 AoM-derived voxels from three exact authored rooms before inserting committed supports. Room (7,4) now renders exactly the decoded FFA three-platform plan: three supports totaling 20 cell-squared, three facades, four climbs, and no residual fourth cap. The terrain topology selftest proves exact-room exclusion does not remove another room and level-specific seed subtraction preserves a legitimate stack at the same X/Z.

## What would falsify it

Generated collision survives inside any complete eight-row authored room, room (7,4) gains a fourth cap or loses one of its three decoded platforms, ordinary seed subtraction removes a stacked level, or the real generator stops reporting the authored-room voxel denominator

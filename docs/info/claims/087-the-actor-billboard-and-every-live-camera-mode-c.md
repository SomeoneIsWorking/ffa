---
id: C087
kind: claim
status: holds
created: 2026-08-25
tags: camera,sprites,terrain,elevation
depends: src/world/diorama_mesh.cpp#build_actor_sprite_batch, src/app/live_scene.cpp#make_live_rig_input, src/render/camera_rig.cpp#CameraRig::solve, tests/world_tests.cpp, tests/room_patterns_tests.cpp, tests/app_tests.cpp, tests/render_tests.cpp
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:21
---

## Claim

The actor billboard and every live camera mode consume one complete terrain-projected player feet anchor; missing-player and level-zero room framing retain the historical pose.

## Evidence

world and room-pattern regressions prove SpriteBatch retains the same projected Y used by player vertices and shadows; app_tests exercises the shipping SpriteBatch-to-RigInput handoff; render_tests prove elevated room/follow/first targets, three-axis smoothing and map cuts while preserving no-player and level-zero targets.

## What would falsify it

any live camera mode aims relative to level zero while SpriteBatch player_y is nonzero; deleting the player_y handoff remains green; or no-player/level-zero historical framing changes

## Re-confirmed 2026-08-25

Full 25/25 Clang verifier passed: world and room-pattern tests prove projected player Y, app_tests proves the shipping SpriteBatch-to-RigInput handoff, and render_tests prove elevated targets, three-axis smoothing/cuts, and preserved no-player/level-zero framing.

## Re-confirmed 2026-08-27

Commit e6827ce passed world, room-pattern, app, and render regressions in the complete 25/25 Clang verifier. The product source plane yields player_y zero unless an explicit walk-surface model raises it; all camera modes still consume the same SpriteBatch player anchor.

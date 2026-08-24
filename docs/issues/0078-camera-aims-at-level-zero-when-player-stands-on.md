---
id: 78
title: Camera aims at level zero when player stands on elevated terrain
status: resolved
symptom: Switching the multi-level vine-cliff room to 3D produces giant enclosing walls and hides the player even though the 2D view shows bounded terraces.
tags: render,camera,terrain,actor,elevation,vine,live
created: 2026-08-25
updated: 2026-08-25
---

## Symptom
In map $00 room (7,5), the live 2D view shows the player on the upper terrace while the 3D room camera is buried among the tall closure walls and the player is absent from the frame.

## Root cause
Terrain projection computes the player feet at the correct Y, but `SpriteBatch` retains only `player_x` and `player_z`. `LiveScene` therefore cannot pass Y into `RigInput`, and `CameraRig` hardcodes `target_y` relative to level zero in room, follow, and first-person modes. On a level-4/5 terrace the view aims several cells below the player.

## Evidence
The private generated topology contributes no automatic support to room (7,5): only the four committed exact supports overlap its footprint, at levels 1/3/4/5. Code inspection shows `wy` is used for actor vertices but omitted from the player anchor at `build_actor_sprite_batch`, while `CameraRig::solve` assigns room target Y=0 and follow/first Y from eye height alone.

### Resolution (2026-08-25)
Root cause fixed at the ownership boundary: SpriteBatch now retains the terrain-projected player Y used by billboard feet; app/live_scene passes the complete X/Y/Z anchor to RigInput; CameraRig room/follow/first modes target and smooth that Y while preserving missing-player and level-zero framing. Focused source, real room-pattern, live handoff, and camera regressions pass, followed by the full 25/25 Clang verifier, selftest, format, structure, and clang-tidy.

---
id: 72
title: Default play spammed invalid-room errors during boot
status: resolved
symptom: The enhanced diorama printed the same native-background error every frame and appeared unusably noisy during a normal ./run.sh launch.
tags: render,performance,logging,boot,native-background
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

SameBoy power-on WRAM is unspecified until the ROM publishes its first room. `build_live_scene` treated those arbitrary map/room bytes as a rejected gameplay room and logged the rejection once per presented frame. Successful connected-world construction also logged a mesh/model line inside the per-room primitive, multiplying normal output by up to 25 streamed chunks. Static `--rom-room` diagnostics additionally demanded an OBJ atlas even with zero sprite vertices.

## Resolution

`build_live_scene` now waits silently until `room_is_in_map` proves the ROM has published a real room. Per-room success details are debug-channel output; `connected_world` owns one aggregate streamed-chunk line. `SpriteGpuCache` accepts the exact empty-actors/empty-atlas state without an error.

## Evidence

Before the fix, a bounded 300-frame `./run.sh --frames 300 --no-vsync` emitted more than 100 identical map-$3b errors. After the fix, a bounded 180-frame real Wayland/Vulkan default launch emitted none; frame work averaged 2.25 ms, maximum 28.76 ms, with 2 startup frames over the 16.74 ms budget. The exact-room headless Vulkan render also completes with 25/25 chunks and no warnings.

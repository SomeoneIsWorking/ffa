---
id: C075
kind: claim
status: holds
created: 2026-08-22
tags: native-renderer
depends: src/app/native_renderer_state.cpp#NativeRendererState::reset, src/app/native_obj_atlas.cpp#NativeObjAtlas::reset_and_seed_required
---

## Claim

Fresh power-on native actor presentation seeds only the 28 proved initial OBJ tiles and waits for executed actor, tile-copy, and palette boundaries instead of interpreting uninitialized gameplay WRAM.

## Evidence

Fresh base and DX runs from power-on: ./build-clang/ffa --headless [--dx] --frames 3000 --replay tests/fixtures/ingame.log --check-native-actors. Base ended actor 7/7, atlas 2560/2560 bytes, zero differences, mutation PASS. DX ended actor 7/7, atlas 2976/2976, palette 64/64, zero differences, mutation PASS. Both startup logs reported 28 boot and zero player/NPC seeds with no garbage-queue failure.

## What would falsify it

A fresh power-on run rejects pre-initialized queue/animation bytes, seeds a gameplay owner before it is presented, or any final strict oracle differs.

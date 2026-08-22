---
id: C076
kind: claim
status: holds
created: 2026-08-22
tags: renderer,persistence
depends: src/app/native_renderer_checkpoint.cpp#NativeRendererCheckpointStore::read
---

## Claim

The native-renderer checkpoint sidecar is bound to the exact executed ROM and SameBoy state, restores committed and pending atlas, palette/raster, and actor presentation fields together, and rejects obsolete schema, mismatched identity, or mutated payload before owner restore.

## Evidence

tests/native_renderer_checkpoint_tests.cpp: 25/25 focused checks on 2026-08-22 cover matching mid-update round-trip and replacement plus pending-record mutation/bounds, v1 schema, changed state, changed ROM, one-byte payload mutation, missing sidecar, and truncation refusals. A 2,936-frame DX replay saved at its ordinary host boundary, then a fresh process restored the resulting state/sidecar and passed actor 5/5, atlas 3,168/3,168 bytes, palette 64/64, and the one-byte atlas mutation control. The native CLI path also refused the same legacy `dx.state` without its sidecar instead of installing mixed guest/native history.

## What would falsify it

A matching checkpoint loses or changes a retained committed/pending field, or an obsolete schema, different ROM/state, malformed pending record, or changed payload is accepted.

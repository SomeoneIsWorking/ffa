---
id: C068
kind: claim
status: holds
created: 2026-08-22
tags: render,assets,patterns
depends: src/app/scene_assets.cpp#SceneAssets
---

## Claim

Initial scene loading and live voxel hot reload resolve the same union of exact-room and pattern model names.

## Evidence

SceneAssets::required_model_names owns the union and both load and reload call it. app_tests proves castle_keep plus the pattern-only conifer, bush and fence are present. The bounded default launcher loads that same union and does not replace it with the exact-room set after the first frame.

## What would falsify it

A live reload reports fewer resolved models than startup, or a pattern-only model disappears after the first presented diorama frame.

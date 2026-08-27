---
id: C068
kind: claim
status: holds
created: 2026-08-22
tags: render,assets,patterns
depends: src/app/scene_assets.cpp#SceneAssets
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:46:08
---

## Claim

Initial scene loading and live voxel hot reload resolve the same union of exact-room and pattern model names.

## Evidence

SceneAssets::required_model_names owns the union and both load and reload call it. app_tests proves castle_keep plus the pattern-only conifer, bush and fence are present. The bounded default launcher loads that same union and does not replace it with the exact-room set after the first frame.

## What would falsify it

A live reload reports fewer resolved models than startup, or a pattern-only model disappears after the first presented diorama frame.

## Re-confirmed 2026-08-25

The generated-terrain source selection added above SceneAssets::load does not alter required_model_names: startup still calls models.load(model_dir, required_model_names()) and hot reload still calls models.reload_if_changed(required_model_names()). The complete verifier passes app_tests, whose scene-asset test retains castle_keep plus the pattern-only conifer, bush, and fence in that shared set.

## Re-confirmed 2026-08-27

Commit e6827ce keeps SceneAssets::required_model_names as the single startup/reload union; app_tests passed in the complete 25/25 verifier and retains castle_keep plus conifer, bush, and fence.

## Re-confirmed 2026-08-28

The 2026-08-28 complete gate passed 29/29 CTest and 16/16 application checks; startup still loads the model union once through SceneAssets before the real room render.

## Re-confirmed 2026-08-28

Commit 9f0f17c passed the complete 29/29 CTest, 16/16 app, structure, format, instrument, and clang-tidy gate; SceneAssets still loads the required model union once and the real room (7,5) render loaded 8/8 models.

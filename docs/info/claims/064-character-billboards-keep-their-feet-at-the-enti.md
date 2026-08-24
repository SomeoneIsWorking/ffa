---
id: C064
kind: claim
status: falsified
created: 2026-08-21
tags: hd2d,render,sprites,camera
depends: src/render/camera_view.cpp#camera_basis, src/render/diorama.cpp#Diorama::render, src/world/diorama_mesh.cpp#build_sprite_batch
reconfirmed: 2026-08-22
verified_at: 2026-08-22 16:12:07
falsified_on: 2026-08-22
---

## Claim

Character billboards keep their feet at the entity world anchor but apply all pixel offsets in camera-right and camera-up, so the normal pitched diorama cannot foreshorten them into the terrain

## Evidence

The same DX save-state room rendered at yaw 35 and pitch 52 before and after the shader change. upright-current.png shows both character cards squashed along the ground; upright-fixed.png shows the same eight sprite quads full-height and screen-upright. render_tests verifies camera up is unit length and perpendicular to the view at pitch 52/yaw 35, and the shipping shader consumes that exact basis.

## What would falsify it

a pitched shipping render visibly foreshortens a character again while the camera-basis test still passes, or feet no longer remain at the WRAM entity-derived world anchor

## Re-confirmed 2026-08-21

Verified 2026-08-21: the same eight-quad DX save-state scene at pitch 52/yaw 35 changes from visibly foreshortened in upright-current.png to full-height in upright-fixed.png; after camera_view extraction the corrected PNG is byte-identical. Full 15/15 CTest, binary selftest, format, structure and clang-tidy passed.

## Re-confirmed 2026-08-21

The full project verifier passed on 2026-08-21 after the camera-basis commit; the before/after upright renders still show world-anchored feet and camera-up pixel offsets.

## Re-confirmed 2026-08-22

The attack regression keeps the player anchor identical when an attack sprite extends the OAM bounds; a real 300-frame enhanced attack run held the anchor at (5.50, 6.00), and the full verifier passed.

## Re-confirmed 2026-08-22

The final attack regression keeps the player anchor fixed when attack OAM expands, while render tests retain the camera-right/up billboard basis; all 20 tests pass.

## Re-confirmed 2026-08-22

Re-verified after the native actor rewrite: render/world tests pass and the strict headless Vulkan render shows 20 semantic billboards; sprite shader camera-up/right offsets and entity-foot anchors remain separate.

## FALSIFIED 2026-08-22

Slot 8 proves entity Y=49 is already the raw OAM metasprite baseline: the old builder added 16, so feet did not remain at the WRAM-derived anchor and the claim falsified itself.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.

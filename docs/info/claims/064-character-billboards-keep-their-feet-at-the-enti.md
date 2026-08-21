---
id: C064
kind: claim
status: holds
created: 2026-08-21
tags: hd2d,render,sprites,camera
depends: src/render/camera_view.cpp#camera_basis, src/render/diorama.cpp#Diorama
reconfirmed: 2026-08-21
verified_at: 2026-08-21 13:01:55
---

## Claim

Character billboards keep their feet at the entity world anchor but apply all pixel offsets in camera-right and camera-up, so the normal pitched diorama cannot foreshorten them into the terrain

## Evidence

The same DX save-state room rendered at yaw 35 and pitch 52 before and after the shader change. upright-current.png shows both character cards squashed along the ground; upright-fixed.png shows the same eight sprite quads full-height and screen-upright. render_tests verifies camera up is unit length and perpendicular to the view at pitch 52/yaw 35, and the shipping shader consumes that exact basis.

## What would falsify it

a pitched shipping render visibly foreshortens a character again while the camera-basis test still passes, or feet no longer remain at the OAM-derived world anchor

## Re-confirmed 2026-08-21

Verified 2026-08-21: the same eight-quad DX save-state scene at pitch 52/yaw 35 changes from visibly foreshortened in upright-current.png to full-height in upright-fixed.png; after camera_view extraction the corrected PNG is byte-identical. Full 15/15 CTest, binary selftest, format, structure and clang-tidy passed.

## Re-confirmed 2026-08-21

Full scripts/verify.sh passed on 2026-08-21 after the camera-basis commit; the before/after upright renders still show world-anchored feet and camera-up pixel offsets.

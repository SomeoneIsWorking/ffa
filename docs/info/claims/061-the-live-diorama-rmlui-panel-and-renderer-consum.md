---
id: C061
kind: claim
status: holds
created: 2026-08-20
tags: ui,render
depends: src/main.cpp#main, src/app/control_panel.cpp#ControlPanel::bind
reconfirmed: 2026-08-28
verified_at: 2026-08-28 00:41:59
---

## Claim

The live diorama RmlUi panel and renderer consume the same ControlState instance, so DX colour, camera, lighting, fog, shadow and grade changes take effect without a restart or duplicated presentation configuration.

## Evidence

2026-08-20: src/app/control_panel.cpp binds each RmlUi data variable directly to ControlState fields; src/main.cpp reads those fields in the same live render callback. A two-frame DX Wayland/Vulkan run loaded LatoLatin, the controls document, all 20 models and exited normally.

## What would falsify it

A control is copied into separate state instead of bound/read from ControlState, or a live run fails to load or render the RmlUi document.

## Re-confirmed 2026-08-20

2026-08-20: ControlPanel::open directly binds all 15 RmlUi fields to the shared ControlState, and the live callback reads that same controls object for palette, camera, look and grade. Default launcher loaded RmlUi on Wayland/Vulkan and completed.

## Re-confirmed 2026-08-21

2026-08-21: the default run.sh DX diorama target loaded RmlUi on SDL Wayland/Vulkan and completed a bounded live-window run; controls still share the live ControlState.

## Re-confirmed 2026-08-21

Default launcher on 2026-08-21 constructed one ControlState shared by the RmlUi panel, camera rig inputs, DX switch, and live renderer; full verify passed after connected-world integration.

## Re-confirmed 2026-08-21

Reconfirmed after adding the independent cast-shadow binding: full 17/17 verification passed; the real launcher opened the same control state consumed by the renderer and exited normally.

## Re-confirmed 2026-08-22

The bounded default launcher opened RmlUi on Wayland/Vulkan and the live callback still reads the same ControlState instance for camera, look, grade and DX selection after SceneAssets reload ownership changed.

## Re-confirmed 2026-08-22

After live-scene extraction, main still passes the one ControlState instance to ControlPanel and reads that same object for palette, camera, look and grade in the live callback; clang-tidy and all 20 tests pass.

## Re-confirmed 2026-08-22

2026-08-22: after 1f5e1fa, main still passes the same controls object to enable_controls and build_live_scene/diorama presentation; 21/21 CTest including render/app/tidy gates passed.

## Re-confirmed 2026-08-22

Re-verified after final main/live-scene wiring: app tests pass, the default ./run.sh enhanced launch completed 181 frames, and one ControlState still feeds both RmlUi callbacks and the diorama build/render loop.

## Re-confirmed 2026-08-27

Commit e6827ce passed control/app/render tests in the full verifier. ControlPanel::bind and the live renderer still consume the same ControlState instance; the terrain ownership change did not introduce another control copy.

## Re-confirmed 2026-08-28

The 2026-08-28 complete metric-calibration gate passed 29/29 CTest, 16/16 app selftests, structure, format, instrument selftests, and clang-tidy; the shared ControlState UI/render boundary remains covered and unchanged by the terrain calibration.

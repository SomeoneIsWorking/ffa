---
id: C061
kind: claim
status: holds
created: 2026-08-20
tags: ui,render
depends: src/app/control_panel.cpp#ControlPanel::open, src/main.cpp#main
---

## Claim

The live diorama RmlUi panel and renderer consume the same ControlState instance, so DX colour, camera, lighting, fog, shadow and grade changes take effect without a restart or duplicated presentation configuration.

## Evidence

2026-08-20: src/app/control_panel.cpp binds each RmlUi data variable directly to ControlState fields; src/main.cpp reads those fields in the same live render callback. A two-frame DX Wayland/Vulkan run loaded LatoLatin, the controls document, all 20 models and exited normally.

## What would falsify it

A control is copied into separate state instead of bound/read from ControlState, or a live run fails to load or render the RmlUi document.

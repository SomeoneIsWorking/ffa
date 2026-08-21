---
id: C067
kind: claim
status: holds
created: 2026-08-21
tags: render,lighting,shadow
depends: src/render/lighting.cpp#make_lighting_frame, src/render/shadow_map.cpp#ShadowMap, src/render/diorama.cpp#Diorama, src/render/shaders/shadow_sample.glsl, src/app/control_panel.cpp#ControlPanel
---

## Claim

The shipping diorama uses one normalized light for both face shading and a matching 1024x1024 PCF depth-shadow projection; disabling cast shadows skips that GPU pass, while character contact shadows remain independently controllable.

## Evidence

./scripts/verify.sh passed 17/17; real Vulkan renders of map 00 room (5,6) at 1024x576 with shadows enabled and disabled produced 492 versus 135 distinct colours and RMSE 1291.28 (0.0197037); the default launcher rendered and exited normally after the resource-lifetime fix.

## What would falsify it

A real frame shows shadow direction disagreeing with lit faces, a mirrored/projection wedge, shadow-on and shadow-off frames are identical, disabling shadows still submits the shadow pass, or the launcher crashes during render or cleanup.

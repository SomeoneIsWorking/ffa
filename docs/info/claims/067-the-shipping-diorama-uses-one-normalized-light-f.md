---
id: C067
kind: claim
status: holds
created: 2026-08-21
tags: render,lighting,shadow
depends: src/render/lighting.cpp#make_lighting_frame, src/render/shadow_map.cpp#ShadowMap::render, src/render/diorama.cpp#Diorama::render
reconfirmed: 2026-08-27
verified_at: 2026-08-27 03:13:58
---

## Claim

The shipping diorama uses one normalized north-west/top-left light for both face shading and a matching 1024x1024 PCF depth-shadow projection; disabling cast shadows skips that GPU pass, while character contact shadows remain independently controllable.

## Evidence

The render test projects the normalized light into the default camera basis and requires screen-left plus screen-up, while its negative world-Z component sends north-facing cliff shadows south onto lower ground. Real Vulkan shadow-on/off renders of map 00 room (5,6) differ on 21,350 of 82,800 pixels in the lower-cliff crop (25.8%, RMS 19.200); the pattern test proves the cliff contributes a full-height terrain wall to the stream submitted by `Diorama` to `ShadowMap`.

## What would falsify it

A real frame shows shadow direction disagreeing with lit faces, a mirrored/projection wedge, shadow-on and shadow-off frames are identical, disabling shadows still submits the shadow pass, or the launcher crashes during render or cleanup.

## Re-confirmed 2026-08-22

Headless shadow-on/off Vulkan captures differ on 25.8 percent of the lower-cliff crop; lighting and pattern tests verify north-west projection and full-height cliff casters, and the full verifier passed.

## Re-confirmed 2026-08-22

The landed north-west light and cliff-caster tests pass; exact headless shadow captures retain a 25.8 percent lower-cliff crop difference, and all 20 tests pass.

## Re-confirmed 2026-08-22

Re-verified after the renderer changes: render tests pass the normalized NW light projection, the final Vulkan image shows cliff shadows cast to the southeast, and the same LightingFrame still feeds surface shading and ShadowMap.

## Re-confirmed 2026-08-27

Commit e6827ce passed render tests, real DX/Vulkan room renders, and the full 25/25 verifier; Diorama still consumes the one normalized lighting frame for face shading and the shadow pass.

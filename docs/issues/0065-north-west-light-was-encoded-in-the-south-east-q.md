---
id: 65
title: North-west light was encoded in the south-east quadrant
status: resolved
symptom: The key light did not read from the requested top-left, and north-facing cliff geometry appeared not to cast a shadow onto the visible lower field.
tags: render,lighting,shadow,cliff,coordinates
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

`make_lighting_frame` described its fixed key as north-eastern, but the camera convention is X east and Z south. Its 41-degree yaw resolved to positive X and positive Z: south-east. A north-facing cliff wall did enter the terrain shadow pass, but the south-east source projected its shadow north onto the raised terrace behind the wall, where the receiver is level with the wall top and the result is effectively hidden.

## Resolution

The authoritative light camera now uses yaw -135 degrees and pitch 55 degrees: negative X, positive Y, negative Z, which is north-west in world space and top-left in the yaw-zero shipping view. Lambert shading and the depth-shadow projection still consume the same LightingFrame. The existing north-facing wall caster now projects south-east onto the lower field.

## Evidence

Render tests project the normalized light into the default camera basis and require screen-left plus screen-up, and require negative Z so the cliff shadow travels south. The pattern mesh test requires exactly 24 full-height positive-Z wall vertices at the cliff front in the terrain stream. Real Vulkan shadow-on and shadow-off renders of map 00 room (5,6) differ on 21,350 of 82,800 pixels in the lower-cliff crop (25.8%, RMS 19.200); both runs report zero warnings.

## What would reopen this

The default-view light projects right or down, the world light has non-negative Z, a pattern cliff lacks its full-height terrain wall, the shadow-enabled and disabled lower-cliff crops become identical, or lit faces and cast shadows use different frames.

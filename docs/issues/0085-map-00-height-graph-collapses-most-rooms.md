---
id: 85
title: Map-$00 height graph collapses most rooms into the base component
status: resolved
symptom: FFA-only generator emits derived elevation in only 19 of 256 rooms because passable connections collapse terraces into the base
tags: terrain,ffa,geometry,heightfield,contour
created: 2026-08-27
updated: 2026-08-27
state_items: S005
---

Investigate additional directional height constraints available in FFA tile classes and connected map topology. Vita remains a visual falsifier only and must not supply product heights.

### Resolution (2026-08-27)
The 19-room count described only chunks with multi-level supports/facades, not missing horizontal levels. The actual defect was dual elevation ownership: room_patterns independently raised cells north of each room's last cliff, inventing 5,012 base-level cells across 177 rooms. The generator now writes all 15,122 horizontal component levels into 256/256 room views, the other 5,358 cells remain facade-owned, and room patterns classify geometry without inferring terrain height. Exact overlays clear generated dot cells. The complete Clang verifier and 256-room Vulkan loader pass.

### Product conclusion (2026-08-27)

The user's subsequent runtime screenshot falsified the premise that this complete projected-depth
field belongs in the product at all. The parser and generator remain diagnostic, but normal runtime
loads neither the field nor exact tall overlays. Shipping geometry uses one source plane and shallow
contour-start semantics (issue #84, C099).

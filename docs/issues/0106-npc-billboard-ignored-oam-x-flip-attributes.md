---
id: 106
title: NPC billboard ignored OAM X-flip attributes
status: open
symptom: East-facing decoded NPC metasprites rendered each 8x8 tile unflipped even when the source metasprite attr carried $20
tags: love,npc,presentation,assets
created: 2026-08-30
updated: 2026-09-30
state-items: S012,S016
---

Root cause: `love/assets/npc.lua` preserved each metasprite attr, but `love/render/sprite_geometry.lua`
discarded it and always copied columns left-to-right. The source east-facing entry already reverses
tile order, so flipping the composed 16-pixel image would swap halves twice.

Resolution: `love/render/sprite_geometry.lua` now applies attr `$20` within each decoded 8×8 tile while preserving
table order. An asymmetric synthetic ROM fixture runs through production actor decoding and
billboard texture creation and distinguishes correct per-tile flip from unchanged pixels and
whole-image flip.

## LÖVE product status (2026-09-30)

`love/render/sprite_geometry.lua` has no per-tile OAM `$20` X-flip path with a focused asymmetric fixture.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

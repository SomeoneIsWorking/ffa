---
id: 106
title: NPC billboard ignored OAM X-flip attributes
status: resolved
symptom: East-facing decoded NPC metasprites rendered each 8x8 tile unflipped even when the source metasprite attr carried $20
tags: godot,npc,presentation,assets
created: 2026-08-30
updated: 2026-08-30
state-items: S012,S016
---

Root cause: `ffa_npc_decoder.gd` preserved each metasprite attr, but `npc_billboard.gd`
discarded it and always copied columns left-to-right. The source east-facing entry already reverses
tile order, so flipping the composed 16-pixel image would swap halves twice.

Resolution: `npc_billboard.gd` now applies attr `$20` within each decoded 8×8 tile while preserving
table order. An asymmetric synthetic ROM fixture runs through production actor decoding and
billboard texture creation and distinguishes correct per-tile flip from unchanged pixels and
whole-image flip.

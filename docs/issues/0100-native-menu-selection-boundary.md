---
id: 100
title: Native inventory had no menu selection boundary
status: open
symptom: The native session could own item, magic, and equipment slots but had no user-facing way to change the selected entry or pause gameplay
tags: native-game,inventory,menu,ffa
created: 2026-08-29
updated: 2026-09-30
state-items: S007,S010,S012,S016
---

Root cause: the inventory port exposed storage and a quick-item action, but the session had no
separate menu state or presentation owner. Adding controls directly to the session would have
coupled input policy, cursor state, and UI rendering to the gameplay orchestrator.

Resolution: `love/game/native_menu.lua` owns an adapted M/Z/X menu state with item, magic, and
equipment pages, edge-driven cursor/page changes, native selection delegation, and a gameplay pause
boundary. `love/app/native_menu_overlay.gd` only renders that state. Spell effects, FFA's full
menu flow, progression, and persistence remain explicit follow-up boundaries.

## LÖVE product status (2026-09-30)

`love/game/native_menu.lua` exists but has no save/load command path or confirmation flow comparable to the retired one; `love/game/save_controller.lua` exists and is unreached from the menu.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

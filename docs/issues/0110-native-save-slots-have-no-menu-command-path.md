---
id: 110
title: Native save slots have no menu command path
status: open
symptom: The menu can select inventory entries but cannot save or load either native slot
tags: native-game,save,load,menu,persistence,love
state-items: S016
created: 2026-08-30
updated: 2026-09-30
---

State: S016. Root cause: love/game/save_store.lua and native_game_session.gd expose checked two-slot save/load APIs, but love/game/native_menu.lua models only item, magic, and equipment pages and emits no persistence command. The shipping input path therefore cannot reach either slot. Success requires a system page with deliberate confirmation, a cohesive save-command controller between menu requests and session snapshot/restore callables, visible success/refusal messages, paused simulation throughout, focused negative tests, and a real-ROM production session round trip.

### Resolution (2026-08-30)
Root cause fixed: `love/game/native_menu.lua` now exposes a four-entry system page and requires a second Z
confirmation; `love/game/save_controller.lua` owns slot I/O plus rollback after a mutating refusal; the
session only routes commands and synchronizes modal input edges. Focused controller/menu tests, the
real-ROM production-session save-mutate-load round trip, and the standalone complete LÖVE project
check pass.

## LÖVE product status (2026-09-30)

`love/game/save_controller.lua` owns transactional save/load with rollback, but `love/game/native_menu.lua` exposes no persistence command; no round trip is proven.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

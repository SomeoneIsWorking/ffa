---
id: 110
title: Native save slots have no menu command path
status: resolved
symptom: The shipping Godot menu can select inventory entries but cannot save or load either native slot
tags: native-game,save,load,menu,persistence,godot
state-items: S016
created: 2026-08-30
updated: 2026-08-30
---

State: S016. Root cause: native_save_store.gd and native_game_session.gd expose checked two-slot save/load APIs, but native_menu.gd models only item, magic, and equipment pages and emits no persistence command. The shipping input path therefore cannot reach either slot. Success requires a system page with deliberate confirmation, a cohesive save-command controller between menu requests and session snapshot/restore callables, visible success/refusal messages, paused simulation throughout, focused negative tests, and a real-ROM production session round trip.

### Resolution (2026-08-30)
Root cause fixed: native_menu.gd now exposes a four-entry system page and requires a second Z confirmation; native_save_controller.gd owns slot I/O plus rollback after a mutating refusal; the session only routes commands and synchronizes modal input edges. Focused controller/menu tests, the real-ROM production-session save-mutate-load round trip, the complete Godot project check, and ./run.sh --check pass.

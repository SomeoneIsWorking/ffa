---
id: 112
title: Native simulation begins before New Game/load selection
status: open
symptom: The default game scene starts advancing canonical new-game state immediately, and native saves can only be loaded after entering gameplay and opening the system menu.
tags: love,startup,save,ui,s016
created: 2026-08-30
updated: 2026-09-30
---

Root cause: love/app.lua makes the gameplay session the scene root, so composition has no pre-game lifecycle owner that can hold simulation while a startup document chooses New Game or one of two native slots. Adding this state to the session would deepen the monolith and mix presentation/input policy with gameplay. Proper fix: make a slim scene shell compose the process-disabled session, a pure startup menu state, and a separate overlay; inspect both save slots through the authoritative save store; load through the existing transactional controller; enable simulation only after selection input is fully released. Success: the zero-argument/default product visibly offers New Game, Slot 1, and Slot 2; empty/invalid slots are refused without leaving startup; startup selection advances zero simulation ticks; a successful choice enters gameplay without leaking confirm input; tests exercise production state and the real scene boundary.

### Resolution (2026-08-30)
Root cause was scene ownership: love/app.lua made the gameplay session the root, leaving no pre-game lifecycle owner and forcing any startup UI toward the session monolith. Replaced the root with a slim shell, kept the session process-disabled, split pure startup navigation from overlay drawing, added authoritative two-slot inspection and transactional startup load, and required complete input release before enabling gameplay. The scheduler change also exposed a false Heal RNG test that measured an entire NPC-advancing fixed tick; the assertion now exercises the shipping spell dispatch boundary directly. A rendered 1280x720 startup frame is correct, the 8-check production scene suite covers New Game/load/empty/invalid/release paths, and scripts/verify.py passes completely: both live oracles, 49/49 CTests, 16/16 native self-tests, every project test, structure/format, and aggregate clang-tidy.

## LÖVE product status (2026-09-30)

`love/app/rom_setup.lua` and `love/app/room_session.lua` compose startup, but the New Game / two-slot selection contract of the retired shell is not reproduced.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

---
id: 100
title: Native inventory had no menu selection boundary
status: resolved
symptom: The native session could own item, magic, and equipment slots but had no user-facing way to change the selected entry or pause gameplay
tags: native-game,inventory,menu,ffa
created: 2026-08-29
updated: 2026-10-04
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

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — the command path existed; it is now proved, not assumed

`love/game/native_menu.lua` and `love/render/native_menu.lua` needed **no code change**. Audited against
bank02 and the guest flow, the path is real and reachable:

- **Four pages**, the fourth being `SYSTEM`: `{save slot 1, save slot 2, load slot 1, load slot 2}`.
- **Explicit confirmation.** `NativeMenu:_select` emits `kind = "execute"` only when the *same*
  `operation`+`slot` is armed and the Z edge repeats; the first Z sets `pending_command` and the message
  `Press Z again to save slot 1`. `_move_cursor`, `_set_page` and `close` all clear the pending command, so
  moving off and back is **not** a confirmation. `App:advance_save_menu` routes the command into
  `SaveController` — the menu never touches the store itself.
- **Rollback route.** `SaveController:execute("load", …)` takes a `SessionSnapshot.capture` rollback point
  *before* `store:load`, and on a failed `restore` re-runs `restore(rollback.snapshot)`. There is
  deliberately **no user-facing "undo"** command: a rollback is automatic after a refused load, not a menu
  entry.
- **Presentation already suffices** — the confirmation and refusal texts ride `view.message`, which
  `NativeMenuRender.draw` already renders.
- **Pause boundary unchanged**: `advance_save_menu` consumes the frame while open.

`love/game/save_controller_selftest.lua` pins it: a save writes through the real codec into the real
store, a load restores it, a refused load leaves the session intact rather than half-loaded, rollback
works, and confirmation is required before an overwrite.

**Known gap, left open rather than papered over:** the SYSTEM page's slot labels are static, so a player
must confirm a load of an empty slot before the store refuses it. FFA's save/load screen shows both slots
with their contents. Closing it needs `App` to push `store:inspect(slot)` into the menu, and no menu API
was added for a caller that does not exist yet.

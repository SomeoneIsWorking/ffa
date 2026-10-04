---
id: 112
title: Native simulation begins before New Game/load selection
status: resolved
symptom: The default game scene starts advancing canonical new-game state immediately, and native saves can only be loaded after entering gameplay and opening the system menu.
tags: love,startup,save,ui,s016
created: 2026-08-30
updated: 2026-10-04
---

Root cause: love/app.lua makes the gameplay session the scene root, so composition has no pre-game lifecycle owner that can hold simulation while a startup document chooses New Game or one of two native slots. Adding this state to the session would deepen the monolith and mix presentation/input policy with gameplay. Proper fix: make a slim scene shell compose the process-disabled session, a pure startup menu state, and a separate overlay; inspect both save slots through the authoritative save store; load through the existing transactional controller; enable simulation only after selection input is fully released. Success: the zero-argument/default product visibly offers New Game, Slot 1, and Slot 2; empty/invalid slots are refused without leaving startup; startup selection advances zero simulation ticks; a successful choice enters gameplay without leaking confirm input; tests exercise production state and the real scene boundary.

### Resolution (2026-08-30)
Root cause was scene ownership: love/app.lua made the gameplay session the root, leaving no pre-game lifecycle owner and forcing any startup UI toward the session monolith. Replaced the root with a slim shell, kept the session process-disabled, split pure startup navigation from overlay drawing, added authoritative two-slot inspection and transactional startup load, and required complete input release before enabling gameplay. The scheduler change also exposed a false Heal RNG test that measured an entire NPC-advancing fixed tick; the assertion now exercises the shipping spell dispatch boundary directly. A rendered 1280x720 startup frame is correct, the 8-check production scene suite covers New Game/load/empty/invalid/release paths, and scripts/verify.py passes completely: both live oracles, 49/49 CTests, 16/16 native self-tests, every project test, structure/format, and aggregate clang-tidy.

## LÖVE product status (2026-09-30)

`love/app/rom_setup.lua` and `love/app/room_session.lua` compose startup, but the New Game / two-slot selection contract of the retired shell is not reproduced.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04)

The session no longer begins before a decision. `love/app.lua` now decodes only presentation assets
in `App:load` and opens the title; `Simulation.new` has exactly one construction site, inside
`App:start_new_game`, so gameplay is structurally unreachable until a choice is made. The five
restated startup literals (19 HP, 6 MP, 2/2/2/2, Will 1 and the hand-written loadout) are **deleted**,
along with seven now-dead requires — the values come from `NewGameState.from_rom`, which is exact at
84/84 bounded bytes, 16/16 script-flag bytes and 16/16 scalars.

FFA's own title supplies the shape: dialog `$1f` resolves through `wWindowTextPointers[$1f]` to
`titleScreenOptions` (02:$5d4c) = **"New Game" / "Continue"**, so the LÖVE title uses FFA's own
labels rather than inventing "Load". `love/game/title_screen.lua` owns the phases:

- `title` — UP/DOWN wrap, Z chooses. Z on *New Game* starts a session; Z on *Continue* opens the
  two-slot list. X is refused: the title is the root and does not fall through into gameplay.
- `slots` — UP/DOWN, Z, X. Z on an available slot loads it; Z on an empty or unreadable slot is
  **refused in place** with `SaveStore:inspect`'s own message; **X always returns to the title**.
- `decided` — terminal; the title closes and the input latch arms so the confirming press does not
  leak into the first gameplay frame.

**Named deviation from the guest:** `menuSelectionTitleScreen` (02:$7bc8) falls back to starting a
new game when Continue is chosen with no readable slot. Silently replacing a load request with a new
game would destroy a save in progress, so an unreadable slot is refused and the title stays up. A
refused load also clears the session rather than leaving a half-loaded world.

**Verified, including a negative control.** Gameplay is unreachable because there is one construction
site, because `App:update` returns before the fixed step and `App:draw` returns the title panel unless
a simulation exists, and because the selftest asserts `simulation`/`room_session`/`inventory`/
`player_vitals`/`progression` are all nil with `tick_count` 0 across 32 title frames plus input. The
agent falsified its own guards: deleting the `update` early-return fails at
`title_screen_selftest.lua:117` and removing the input latch fails at `:190`. **Removing the draw
guard fails nothing**, because LÖVE's `--headless` mode never calls `love.draw` — so the headless
smoke is explicitly *not* evidence for the draw path and is not claimed as such.

`love/app/probe.lua` now reports `at_title` and `title_phase` instead of a bare `ready:false`, so a
control client can see which screen it is on.

Two limits, recorded rather than hidden: this host has no display or Vulkan, so **no rendered title
frame could be captured** — the presentation is the shared `NativeMenuRender` panel, not FFA's title
art (map `$07` / bank `$0B` logo), which no LÖVE owner decodes. And a load refusal is now visible in
the panel footer instead of being silent.

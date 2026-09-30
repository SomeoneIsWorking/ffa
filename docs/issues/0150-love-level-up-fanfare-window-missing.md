---
id: 150
title: LÖVE level-up lacks the FFA $21 fanfare window and re-emits stale $12 rows
status: open
symptom: The bounded level-up lifecycle differential cannot run because 21 of 160 guest events belong to a dialog $21 that LÖVE never opens, and the preview handoff synthesizes six $12 frame rows the guest does not draw.
tags: love,level-up,window,presentation,oracle
created: 2026-09-30
updated: 2026-09-30
state-items: S006,S010,S017
---

## Root cause

The retained guest producer `src/app/level_up_lifecycle_oracle_main.cpp` traces one bounded
five-input Power route as 160 ordered events, of which 21 are dialog `$21`: one `frame_setup`
(tick 2), eight `frame_row` (ticks 3-10), three `content_item` (ticks 10-12), nine `close_step`
(ticks 162-170) across the `$96`-tick hold. `love/game/level_up_window.lua` declares only the
`$12/$13/$14/$1a/$15` status dialogs and the `$17/$18/$19` chain; there is no `$21` window, no
fanfare hold and no fanfare close anywhere under `love/`.

Separately, at the preview-to-`$1a` handoff `_tick_content` sets `phase = OPENING` while the active
dialog is still `$12` and the transition is the completed `$18` one, so `Window:view()` appends a
synthesized `$12` layer carrying a stale `6/6` row state the guest never draws.

Measured: composing the shipping LÖVE owners over the same route emits 149 events against the
guest's 160; removing the `$21` events makes the first 72 events match exactly, and the final state
is already correct (level 2, stats `[3,4,2,3]`, HP 19/19, MP 6/6). The level-up *rules* are ported;
the presentation lifecycle is not.

## Required resolution

Port the `$21` window as a real owner (one setup tick, eight row draws, three content items, the
`$96`-tick hold, nine-step close), stop synthesizing the stale `$12` layer in `Window:view()`, then
restore `tools/check_level_up_lifecycle_oracle.py` retargeted at a `love/oracle/level_up_lifecycle.lua`
runner. Acceptance: 160/160 ordered events exact and the removed-preview-refresh mutation rejected.
The music leg (guest temporary request `$1c` and restore of `$07`) stays blocked on issue 152.

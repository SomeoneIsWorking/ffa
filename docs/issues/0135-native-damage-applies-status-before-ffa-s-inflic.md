---
id: 135
title: Native damage applies status before FFA's infliction window
status: resolved
symptom: A successful native status roll mutates player flags, timers, Moogle defense, and presentation immediately instead of opening FFA dialog 20 and applying the status only after its labels are dismissed
tags: love,status,window,timing,combat,S016
created: 2026-08-31
updated: 2026-10-04
state-items: S016
---

State: S016. Root cause: the production damage boundary called the immediate status helper, so it combined RNG resolution with durable mutation and had no owner for giveStatusEffect's deferred dialog transaction.

### Resolution (2026-08-31)
Split post-hit RNG from application, added a source-derived status-window state owner plus
drawing/controller peers, and made the session pause all gameplay while the transaction opens,
scans Moogle-to-Poison labels, requires fresh dismissal input, closes, then applies the status,
refreshes derived combat state, and records exact SFX/music request IDs. Focused pure and real-ROM
production tests cover exact timing, held-input isolation, multiple labels, deferred Moogle DP, and
lethal-hit completion. The controller now also follows `setTemporaryMusic` for every lower status:
Moogle selects `$12`, the others select `$1e`, and the persistent selection returns only after the
final lower status clears.

## LÖVE product status (2026-09-30)

`love/game/status_infliction.lua` owns the deferred window and records SFX/music requests, but nothing plays them and no LÖVE test pins the full label cadence: issues 0151 and 0152.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — the ordering was already correct; what was missing was the proof

**Nothing was wrong with the ordering.** The LÖVE path already matched the guest: `App:queue_status_after_hit`
→ `Infliction:begin`, and `App:advance_status_window` applies the status only inside
`if result.completed`.

The guest's order, for the record: `playerHit` `01:$50ac-$50f8` does `getTotalDP`, damage,
`subHP $50d8`, `playSFX($0d) $50db`, then the roll (`getRandomByte`/`swap A`/`and A,B`/`and A,C`/
`and A,$0f` at `$50e9-$50f2`), then `call giveStatusEffect`. `giveStatusEffect` at `02:$77af` tests
bit 4 → an immediate `startStatusEffectAfterWindow` for Fuji with no window; otherwise `swap A`,
`playSFX($06)`, function `$38`, `wDialogType = $20`. `windowStatusEffectInflictedDrawStatus` at `$77f1`
rotates the nibble-swapped mask from bit 7 downward and hands the menu to `$26 = windowWaitForAnyButton`
(`$4814`) after each label, so the order is **Moog, Ston, Dark, Pois** with one dismissal per label.
`windowCloseStatusEffectInflicted $781e` falls through into `startStatusEffectAfterWindow $7827` only
once the close finishes. Music is `$12` under Moog and `$1e` otherwise (`$782d-$7837`).

What was added is the proof plus two contract boundaries that had none: the window must never hand the
status out before it closes, and it must refuse the Fuji bit-4 path, which the guest applies without a
window. Both are asserted in `love/game/oam_flip_and_projection_selftest.lua`, along with the label
order, one-dismissal-per-label, and fresh-press-versus-held.

`tools/check_player_status_consequence_oracle.py` was deliberately **not** extended: it exercises
`calulateAPDP`'s Moogle-zero transaction and 24 sprite selections, and the infliction window is not
observable through it. Touching it would only risk a gate that is currently exact at 29/29.

**Known hole, stated rather than hidden:** `App:advance_status_window` (`love/app.lua`) is the only place
the window's completion becomes `player_status:inflict` plus `music_request`, and the selftest models
that boundary rather than driving `App`, which needs a LÖVE host. If `App` ever applies the status
outside `if result.completed`, no test in the tree would catch it.

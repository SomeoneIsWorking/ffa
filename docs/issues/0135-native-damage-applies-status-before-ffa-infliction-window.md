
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

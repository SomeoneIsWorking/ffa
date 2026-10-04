---
id: 101
title: Native magic selection had no spell effect boundary
status: resolved
symptom: The native menu could select a known spell but casting it did not spend mana, consume Will, or change player state
tags: native-game,inventory,spell,ffa
created: 2026-08-29
updated: 2026-10-04
state-items: S007,S010,S012,S016
---

Root cause: native magic selection stopped at an equipped ID. The FFA Cure spell also has a
different effect path from Cure-family items: it spends its decoded mana cost, uses the random
byte with the spell field as divisor, adds the remainder to a Wisdom-scaled quotient, and applies
a Will-derived factor before clearing Will.

Resolution: `love/game/spell_effects.lua` ports the evidenced Cure spell `$01` calculation and
Heal spell `$02` status-clearing result, while the session's adapted V key owns the conditional
random-state advancement, mana spending, Will consumption, HP application, and status mutation
through the existing native owners. Other spells, status presentation, and damage effects remain
explicit gaps; hit-driven status infliction and periodic timing are tracked by issue 102.

## LÖVE product status (2026-09-30)

`love/game/spell_effects.lua` exists; its Cure/Heal arithmetic has no focused LÖVE selftest and no live guest differential.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — a differential found a real bug in the Cure addend

`tools/check_spell_effect_oracle.py` exits 0 at **18/18** (13 Cure, 5 Heal, plus 3 negative controls:
insufficient mana ×2 and a defeated player) across 7 compared state fields, 12 declared inputs and the
16-byte decoded spell record. `--selftest` rejects six injected mutations plus a narrowed 16/18 denominator.

Ground truth is bank02 `doSpellOrItemEffect` at `$6fb4`, verified with `scripts/build-rom.sh` →
**byte-identical**.

**The disassembly listing is wrong in one place, and reading the ROM bytes changes the answer.** The
listing shows a `push AF` before `call C, endMoogStatusEffect` at `02:707a`; the ROM byte there is `$dc`.

- **Cure `$01`** divides the random byte by the record's element field (`divisor` = 20 for Cure) and then
  **discards both results** — `ld L,A` / `ld H,$00` overwrite the quotient and `ld B,$00` zeroes the
  remainder before `add HL,BC`. The addend is therefore **`wisdom * will_factor + divisor`**, with
  `will_factor` derived as `(charge + $40)` → `swap` → two `rrca` → `and $03`.
- **Heal `$02`** clears Pois/Dark/Stone/Moogle through the `$0f` selector and leaves Fuji. Because the
  listing's phantom `push AF` means the final `pop AF` restores the *spell ID*, the register tail's
  `cp A, $02` **matches** and `useWillCharge` is never called — **Heal keeps the Will charge.**

**The bug:** `love/game/spell_effects.lua` computed `quotient * wisdom * will_factor + remainder`. The
differential proves it could have caught this — with the old formula the run reports
`first spell-effect divergence: cure_cast_register_south.final_hp: guest=53 native=49`. The owner now
computes `wisdom * will_factor + divisor` and reports `divisor`, `discarded_quotient` and
`discarded_remainder`, so the discarded work is visible rather than implicit.

**A second gap the same differential found:** `PlayerEffects:cast_equipped_spell` had no defeated-player
guard, though the guest returns before it reads the spell ID when `wHPHigh|wHPLow == 0`.

**Carried forward, not guessed:** the caller's register at the Cure add site. The guest's `add HL,BC`
takes C from `divMod`'s `ld C, A`, so the caller's C does not reach the heal — but that was proven
empirically, not from the listing, so `cast_register_c` is kept as a declared case input with a case
(`cure_cast_register_south`) that pins the independence. Spells `$03`-`$08` and the Heal-family items
(`$0e`-`$12`, which *do* consume Will because their record's element high byte is `$00`) remain outside
this differential, so "other spells remain gaps" stands. Whether Heal leaving Fuji set is intended is not
something the disassembly states.

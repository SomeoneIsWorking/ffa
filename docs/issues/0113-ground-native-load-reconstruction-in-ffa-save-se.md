---
id: 113
title: Ground native load reconstruction in FFA save semantics
status: resolved
symptom: Native load restores durable player state but leaves the already-running authored NPC roster in its current transient state, while project state incorrectly describes the gap as NPC runtime persistence.
tags: love,save,persistence,re,s016
created: 2026-08-30
updated: 2026-10-04
---

## Root-cause question

Determine which FFA state is actually persisted and which state is reconstructed on load before
changing the native schema or lifecycle. The bank 02 save path writes four explicit WRAM ranges
(49 + 50 + 16 + 8 bytes) and the load path synthesizes a room-load script; live NPC objects and the
two-byte random state are not in those ranges.

## Evidence target

Map the exact ranges and the eight-byte room-resume record, prove that live actor runtime and RNG
state are outside the save set, then make native load rebuild transient room state from the current
RNG while restoring only durable save fields. Add a regression through the shipping session boundary
and correct project-state wording.

### Resolution (2026-08-30)
Claim C116 proved the persistence assumption backwards: FFA saves 123 durable payload bytes plus a terminator, excludes RNG/Will/NPC/projectile runtime, and reconstructs the room on load. Native schema v3 now excludes those transient fields; the session retains current RNG and Will subpoint, resets charge to 1, recreates all authored actors through the shared spawn path, clears projectiles, and uses a non-reconstructing rollback seam. Focused real-ROM checks pass.

## LÖVE product status (2026-09-30)

Claim C116 is restored; the LÖVE durable/transient split has no live guest differential — issue 0149.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — the reconstruction was already grounded; verified rather than rewritten

From bank02 `jp_02_71fb` / `loadSRAMInitGame`:

- `getGraphicsAndMusicState` writes exactly **8 bytes** at `wDialogX` (`$d4a7`): map, room-X, tile-X
  low/high, player form, music, and the two metatiles. **That is the whole resume record.**
- `getGraphicsAndMusicState` + `formatSaveHeader` + the four `writeDEtimesBtoSRAM` blocks give
  49 + 50 + 16 + 8 = **123 durable payload bytes** plus the `$c6` terminator.
- The load path *reconstructs* rather than restoring: `loadSRAMInitGame` copies the names, re-primes
  `wWillCharge` to `1`, rebuilds `wKnownMagicSpells` from the magic inventory, recomputes
  `wEquipmentInventoryPowers`, restarts the status timers through `startStatusEffects`, and synthesises a
  room-load script from the 8-byte record. RNG (`wRndState0/1`) and the Will charge are outside those
  ranges.

So the LÖVE split is: restore the 22 durable fields, **re-prime from live state** instead of persisting
`will` / `random` / `equipment_powers`, and clear the transient runtimes (attack timeline, projectiles,
status infliction, attack dispatch). `SaveCodec.encode` genuinely never writes `facing`, `will`,
`random_state`, status durations or equipment powers — they are `OPTIONAL_FIELDS` accepted only for older
saves.

The new selftest pins the **negative** half as well: after a load the live Will charge, Will subpoint and
RNG are **untouched**, and the facing is **not** replaced, because the guest's record carries no facing.

`tools/check_save_contract_oracle.py` is unchanged at **123/123 durable bytes with 0 excluded transients
carried**, and `check_new_game_state_oracle.py` unchanged at 84/84. That second figure matters here: those
oracles compare **bytes**, which is why the script-flag bit inversion in issue 0154 could pass them while
every flag meant the wrong bit.

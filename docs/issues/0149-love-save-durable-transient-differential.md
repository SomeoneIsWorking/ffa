---
id: 149
title: LÖVE durable/transient save split has no live guest differential
status: resolved
symptom: The LÖVE save envelope round-trips its own fields, but nothing proves its durable range matches FFA's 123 payload bytes and terminator.
tags: love,save,persistence,oracle,ffa
created: 2026-09-30
updated: 2026-10-04
state-items: S010,S016,S017
---

## Root cause

Claim C116 maps every bank02 `$7266-$7288` write (49 + 50 + 16 bytes plus the eight-byte
map/room/player/form/music/metatile resume record and the `$c6` terminator) and the excluded
transients (`wRndState0/1`, NPC and projectile runtime, `wWillCharge`, `wWillChargeSubPoint`).
`love/game/save_codec.lua`, `save_store.lua` and `session_snapshot.lua` own the LÖVE envelope and
`love/save_selftest.lua` covers its round trip, but no instrument observes a guest save writer while
the native side saves — so "durable" in LÖVE is currently an assertion, not a comparison.

## Required resolution

Port the guest save-writer observation as a `love/oracle/` runner over `love/game/save_codec.lua` and
`session_snapshot.lua` and restore a comparator that rejects a save that writes an excluded
transient address. Denominator must be the full 123-byte payload, not a sampled subset.

## Resolution (2026-10-04)

A new guest producer `src/app/save_contract_oracle_main.cpp` drives bank02 `jp_02_71fb` and reports
every byte the save writer emits. `tools/check_save_contract_oracle.py` compares it against the LÖVE
writer and **exits 0 at 123/123 durable bytes across 4 blocks**, plus the 8-byte resume record and
the `$c6` terminator, with **zero excluded transients carried**.

It found two real defects in the LÖVE split, both fixed:

- `encode` was persisting four fields the guest never writes — `wWillCharge` (`$d858`),
  `wWillChargeSubPoint` (`$d880`) and the RNG pair `wRndState0/1` (`$c0b0-$c0b1`). `jp_02_71fb`'s
  payload never reaches them, `loadSRAMInitGame` re-primes the Will charge to `$01` and the guest
  reseeds its RNG after a load.
- `equipment_powers` was required by both validators even though `wEquipmentInventoryPowers` (`$d6b3`)
  sits below the saved block and `Inventory:restore` recomputes it with `project_equipment_powers()`.
  A decoded save that never carried the field was being rejected as malformed.

`decode` now tolerates the absence of `will`, `random` and `inventory_powers` exactly as it already
did for `random_state`, and omits `equipment_powers` entirely when the save had none rather than
claiming an empty one. Status durations are no longer persisted, so a load re-primes each active
status to its full duration from the flag byte — the guest's own behaviour, and the selftest now
asserts the re-primed 480 rather than the fixture's elapsed 473.

Six ranges remain excluded and are refused rather than carried: NPC runtime, projectile runtime, the
RNG pair, the Will charge and the Will subpoint. `tools/measure_plateau_heights.py`-style
instrumentation is not involved; this comparator needs only the player's ROM through the producer.

## The sixteen bytes without a field of their own (2026-12-25)

None of them costs the player anything, and each now says why in `love/oracle/save_contract.lua` (the selftest refuses one without a
reason): three are the file's magic and checksum, which the LÖVE file has its own of; eight are attack, defence and magic sums, worked
out again on load or at the cast; four are the place, held in the world's own coordinates; and one is the amount of the item in hand, which
stays in its slot. `love/app/save_resume_selftest.lua` saves with a potion in hand, drinks it and gets it back.

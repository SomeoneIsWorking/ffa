---
id: C049
kind: claim
status: holds
created: 2026-08-12
tags: collision,re,objects
depends: third_party/FFA-Disassembly/src/bank03_npc.asm
---

## Claim

No NPC in this ROM uses collision mode 0, 2, 4 or 6: the 191-record npcDataTable uses only modes 1, 3, 5 and 7 — and mode 5 (WATER) has two NPCs, so water does not need a boat

## Evidence

spawnNPC (03:$42bd) computes HL = type*24 + npcDataTable (03:$5f5a) and passes byte 0 of the record as createObject's C, i.e. the collision byte. The table is bounded by the next symbol, NPCSpawnPointers at 03:$7142: $7142-$5f5a = 4584 bytes, which divides by the stride 24 EXACTLY 191 times with no remainder — an independent confirmation that the stride read off the shifts (add HL,DE twice then three doublings = *24) is right. Histogram over exactly those 191 records: mode 1 = 178, mode 3 = 8, mode 5 = 2 (#94 and #95, both $95), mode 7 = 3 (#12/#13/#14, all $87), and modes 0, 2, 4 and 6 = ZERO. Combined with the createObject call-site enumeration (claim C048), modes 4 and 6 have NO static caller and NO NPC, leaving only the two unresolved dynamic C values — the boss path (04:$43e9) and the projectile path (09:$426d). Mode 5 being present corrects an earlier assumption of mine that water collision needs a boat: two NPCs carry it, so spawning either exercises the water branch.

### Important consequence, derivable from data already in hand

**Mode 2 has ZERO NPCs and no static createObject caller — yet it was OBSERVED 56 times** in a
30000-frame run (and 8 times in 8000), all verified against the guest's own answer. So the two
dynamic paths demonstrably produce modes that appear in no table and at no static call site.

That means "no NPC uses mode 4 or 6" must NOT be read as "modes 4 and 6 are unreachable". Mode 2
is the counterexample sitting in the same data. The honest status of 4 and 6 is *no source found
yet*, with the search narrowed to two routines — the boss path (04:$43e9) and the projectile path
(09:$426d, whose C arrives via `pop BC` from its own caller, so it needs one more hop).

## What would falsify it

the table's LENGTH rests on NPCSpawnPointers being the next thing in the bank, not on a terminator or a count read from code. If npcDataTable actually runs past it, the histogram is truncated and modes 4/6 could appear later — note that reading unbounded to the end of the bank DOES show modes 4 and 6, first at records #197 and #199, i.e. immediately past the boundary, so this claim depends entirely on the boundary being real. The exact 191-record division is evidence for it but not proof. Falsified if a live run produces a mode 4 or 6 call, or if an NPC type above 190 is ever passed to spawnNPC.

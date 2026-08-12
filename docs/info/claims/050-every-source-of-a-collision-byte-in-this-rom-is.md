---
id: C050
kind: claim
status: holds
created: 2026-08-12
tags: collision,re,objects
depends: third_party/FFA-Disassembly/src/bank04_boss.asm, third_party/FFA-Disassembly/src/bank09_projectiles.asm
---

## Claim

Every source of a collision byte in this ROM is enumerated: modes 4 and 6 are used by NOTHING and are dead branches

## Evidence

The mode is createObject's C argument (claim C048), createObject has exactly seven callers (verified complete: no jp, no dw, and no raw $74 $0a bytes anywhere in the byte-identical listing outside those seven), and all seven are now resolved. FOUR ARE STATIC: 00:$0c04 initObjects C=$40 (mode 0); 00:$0ede specialEffectInit C=$07 (mode 7); 01:$509e player C=$c9 (mode 1); 01:$5d71 C=$40 (mode 0). THREE WERE DYNAMIC AND ARE NOW TABLE LOOKUPS OR CONSTANTS: 04:$43e9 bossCreateObjects does 'ld C,$20' at $43da with nothing touching C before the call, so mode 0; 03:$42da spawnNPC indexes npcDataTable (03:$5f5a, bounded by NPCSpawnPointers at $7142, 4584/24 = EXACTLY 191 records) giving mode 1 x178, 3 x8, 5 x2, 7 x3; 09:$426d spawnProjectile indexes projectileDataTable (09:$4479, bounded by data_09_46f9, 640/16 = EXACTLY 40 records) taking byte 0 into C at $424b, pushing it at $424e and popping it at $4268, giving mode 0 x7 and mode 2 x33. Both tables divide with ZERO remainder at the stride read off the code's own shifts. UNION over every source: modes 0, 1, 2, 3, 5, 7 are used; modes 4 and 6 are used by NOTHING. This also explains the last observation that had no static source: mode 2 was seen 56 times live and is the projectile class.

## What would falsify it

each table's LENGTH rests on the next symbol in rom.sym marking its end, not on a terminator or a count read from code — the exact zero-remainder division at the code's own stride is strong evidence but not proof, and reading npcDataTable unbounded past its boundary DOES show modes 4 and 6 at records #197/#199. Falsified immediately if any run ever reports a mode 4 or 6 call: the probe prints the per-mode census every run for exactly this reason. Also falsified if a caller of createObject exists that the listing does not show as a call, or if spawnNPC/spawnProjectile can be passed a type index beyond its table.

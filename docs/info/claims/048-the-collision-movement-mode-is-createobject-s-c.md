---
id: C048
kind: claim
status: holds
created: 2026-08-12
tags: collision,re,objects
depends: third_party/FFA-Disassembly/src/bank00.asm
---

## Claim

The collision movement mode is createObject's C argument, and mode 7 is the SPECIAL EFFECT class — not dead code

## Evidence

getObjectCollisionFlags (bank00:$0c6d) reads the mode from wObjectRuntimeData[slot*16 + 2]. Watching that byte on a live run named two writers, $0a97 and $0c97; $0a97 is inside createObject (00:$0a74), whose 'ld [HL], C' at $0a96 stores it — so the mode is createObject's C argument. The ROM has exactly seven callers of createObject and four pass C statically: 00:$0c04 initObjects.loop_2 C=$40 (mode 0, and $40 & $f0 == $40 is exactly the projectile branch condition at $18e1, which independently corroborates claim C046's projectile finding); 00:$0ede specialEffectInit C=$07 (MODE 7); 01:$509e C=$c9 (mode 1, the player, matching the $c9 check-state.sh asserts); 01:$5d71 C=$40. The other three are dynamic: 03:$42da reads C from NPC definition data, 04:$43e9 (boss) and 09:$426d (projectiles) take it from further back. Cross-checked against live measurement: watching $c202/$c242 over a 6000-frame run shows $0a97 writing $40 to slot 0 and $0c97 toggling $c1/$c9 on slot 4, both matching the static values.

## What would falsify it

modes 4 and 6 appear at NO static call site, so this enumeration does NOT prove they are unused — they could arrive through any of the three dynamic C values, most plausibly the NPC table at 03:$42da. Falsified as an enumeration if a caller of createObject is found that this list misses (it was built by grepping 'call createObject'; an indirect call or a jump table entry would be invisible to that, the same method failure C026 warns about). The mode-7 half is falsified only if specialEffectInit's C=$07 is not reached in play — it is a static read, not an observed call, because no run has yet produced a special effect.

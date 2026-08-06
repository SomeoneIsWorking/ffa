---
id: 19
title: Ghidra's decompiled C hid a PUSH/POP register swap; the raw disassembly showed it
status: resolved
symptom: The door-value base pointer was ambiguous in the decompiled C — 'param_1 + 2' could have been either of two pointers
tags: ghidra,re,technique
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** loadRoomMetaTilesTemplated does `PUSH DE / PUSH HL / ... / POP DE / POP HL`. Because the stack is LIFO, that SWAPS the two registers. The decompiler's model of this calling convention is approximate, so its parameter naming carried the swap silently and the base looked like it could be the room data pointer.

**Fix:** disassemble the narrow window (FfaDisasm.py over $255d-$2580). Fifteen instructions made it obvious: DE ends up as the map table pointer, +2 gives room_addr+6, and HL becomes the room data pointer. That turned template decoding from 74/80 to 80/80.

**Technique to reuse:** when decompiled C leaves register plumbing ambiguous, do not decompile a fifth function to chase it — disassemble twenty instructions with a named reason. The skill's own guidance says exactly this and it was right.

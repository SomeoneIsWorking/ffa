---
id: C041
kind: claim
status: holds
created: 2026-08-12
tags: re,world,scripts
depends: third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank01_player.asm
---

## Claim

Warps are SCRIPT DATA, not an exit table: scriptOpCodeLoadRoom (bank00:$11b7) takes 'db map, sceneId' with sceneId = (roomX << 4) | roomY, and that is the same room packing the DX colour chain uses

## Evidence

Chain read end to end in the disassembly. scriptOpCodeLoadRoom (00:$11b7) does 'ld A,[HL+]; ld B,A; ld A,[HL-]; ld C,A' — B = script byte 0, C = script byte 1 — then calls loadMapWithShutterEffectSequence_trampoline (00:$11c8) every frame until wScriptOpCounter returns to 0, an 8-step jumptable at 01:$413c. Step 3, drawRoomFromMap (01:$4387), unpacks: E = C, D = E & $0f, E = swap(E) & $0f, A = B, call loadMap. loadMap (00:$26dc) writes wRoomY from D ($273b) and wRoomX from E ($273f). So roomY = sceneId & $0f and roomX = sceneId >> 4, i.e. sceneId = (roomX << 4) | roomY — INDEPENDENT corroboration of the packing the DX page lookup uses, from a code path that has nothing to do with colour. VERIFIED LIVE: 20000 frames from dx.state, --trace 00:$11b7 and 00:$11c8. Every hit has HL=$d614 (one script instruction, re-entered 292 frames across 8 completions) and BC=$0074 at the trampoline — map $00, sceneId $74 = room (7,4). The explorer's observed route warps to exactly (7,4), four times. There is NO warp/exit table: the destination is operand bytes in script data, so a static extractor cannot enumerate warps without walking the scripts.

## What would falsify it

if a loadMap call is observed whose destination did not come from a script opcode's operand bytes — e.g. a hardcoded exit table in a map header — then warps are not purely script data. Trace 00:$26dc and check every hit is reached from 01:$4387, 01:$434f (minimap restore) or 01:$4261/$42a0 (minimap load).

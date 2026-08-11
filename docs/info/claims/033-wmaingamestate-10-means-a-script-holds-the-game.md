---
id: C033
kind: claim
status: holds
created: 2026-08-12
tags: scripts
depends: third_party/FFA-Disassembly/src/bank00.asm
---

## Claim

wMainGameState $10 means a SCRIPT holds the game, not a room transition: startScriptIfRequested (bank00:$318f) saves the real state into wScriptMainGameStateBackup ($d86e), writes $10, and sets bit 3 of wMainGameStateFlags, which src/memory.asm names 'freeze the player'; scriptOpCodeEND ($32aa) restores the backup and clears bits 1,2,3. So $10 is not something a frame counter waits out — it ends when the script's END opcode runs.

## Evidence

third_party/FFA-Disassembly/src/bank00.asm:8047-8060 (startScriptIfRequested) and :8218-8228 (scriptOpCodeEND); src/memory.asm:24-27 names bit 3. Observed live: a 6000-frame --explore run from dx.state ended at wMainGameState $10 wMainGameStateFlags $0e (bits 1,2,3 set) with 622 unstick presses, every one of them while wMainGameState != $00.

## What would falsify it

an observed wMainGameState $10 with wScriptCommand ($d85a) zero and the script stack empty — that would mean $10 is set by something other than the script entry path

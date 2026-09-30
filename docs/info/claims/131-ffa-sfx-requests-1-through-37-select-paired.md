---
id: C131
kind: claim
status: holds
created: 2026-09-04
tags: audio,sfx,apu,ffa
depends: src/app/sfx_register_oracle_main.cpp, third_party/FFA-Disassembly/src/bank00.asm
---

## Claim

FFA SFX requests 1 through 37 select paired channel-1/channel-4 bytecode programs whose decoded
duration and register-event streams total 178 events, with explicit finite termination or source
loops.

## Evidence

The retained guest producer `src/app/sfx_register_oracle_main.cpp` runs
`soundEffectPlay`/`soundEffectPlayStep` from the byte-identical supplied ROM and decodes all 37
requests into 178/178 channel register events, its CTest `--selftest` reporting a 37/37 request
denominator.

## What would falsify it

Any supplied-ROM request produces a different register byte, event tick, termination tick, or loop
span than the decoder under test.

## LÖVE status

**No LÖVE owner.** The LÖVE tree has no APU program decoder, synthesiser or playback owner; it
records semantic SFX request IDs only (for example `love/game/status_infliction.lua` records request
`$06`). Issue 0150 names the missing audio owner and the comparator to rebuild
(`tools/check_sfx_register_oracle.py`).

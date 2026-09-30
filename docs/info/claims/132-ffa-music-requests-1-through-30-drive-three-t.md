---
id: C132
kind: claim
status: holds
created: 2026-09-04
tags: audio,music,apu,ffa
depends: src/app/music_register_oracle_main.cpp, third_party/FFA-Disassembly/src/bank00.asm
---

## Claim

FFA music requests 1 through 30 select three-track channel-2/channel-1/channel-3 programs, whose
lifecycle through the guest sound engine is 649,606 frames and 1,042,955 ordered DMG register writes
across all 30 requests (5 finished, 8 repeated-state loops, 17 still active at a 30,000-frame bound).

## Evidence

The retained guest producer `src/app/music_register_oracle_main.cpp` initialises the byte-identical
guest sound engine per request, records named pulse/wave/pan writes frame by frame with source-ended
and source-halt lifecycle outcomes, and keeps its CTest `--selftest` denominator.

## What would falsify it

Any request/frame produces a different ordered register write or a different lifecycle outcome than
the decoder under test.

## LÖVE status

**No LÖVE owner.** Room and status music requests reach a semantic sink only
(`love/game/room_story_events.lua`, `love/game/status_infliction.lua`); nothing decodes or sequences
music in the LÖVE host. Issue 0150 names the missing audio owner and the comparator to rebuild
(`tools/check_music_register_oracle.py`).

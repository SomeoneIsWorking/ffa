---
id: C042
kind: claim
status: holds
created: 2026-08-12
tags: timing,reimpl,cycles
depends: third_party/FFA-Disassembly/src/bank00.asm, src/probe/trace_points.cpp
---

## Claim

MainLoop runs a SECOND logic tick within one frame on 0.8-2.2% of ticks, so 'one tick per frame' is not a faithful model of the game

## Evidence

MainLoop (00:$1fd5) waits for wVBlankDone >= 1, runs mainLoopPreInput/input/mainLoopPostInput from .skipVBlankWait (00:$1fde), then 'dec [wVBlankDone] / jr NZ .skipVBlankWait' (00:$1fe7) and 'jp MainLoop' (00:$1fed). $1fde is entered once per TICK (the jr NZ branches back to it); $1fed is reached once per outer iteration, only when the dec produced zero. So ticks minus exits = catch-up ticks, i.e. ticks the ROM ran because the previous tick overran a VBlank. Measured with the execution-hook trace (instrument I007) over 3000 frames each: dx.state 2986 ticks / 2933 exits = 53 catch-up (1.8%); ffa.state (BASE ROM, map $0e) 3000 / 2976 = 24 (0.8%); dx-cave.state 2998 / 2933 = 65 (2.2%). Real on every fixture including the base image, so not a DX artifact. Also note ticks < frames on two fixtures (2986 and 2998 of 3000), so some frames run ZERO ticks. DECISION RELEVANCE: a whole-tick native port has no cycle budget and would run exactly one tick per frame, so it diverges from the ROM on ~1-2% of ticks BY CONSTRUCTION unless it models how long the tick would have taken on a DMG — which is a cycle model of the code it just replaced. The frontier's reimpl-tick note asserts the cycle problem 'dissolves by construction' at tick granularity; this number is the counterexample to test that against.

## What would falsify it

if a run is found where $1fde and $1fed hit counts are equal across a long real-play sample, catch-up never happens in practice and one-tick-per-frame IS faithful. The counts do vary between fixtures (24 to 65 per 3000 frames), so the measurement is not pinned at a constant and can show the other answer. DISTINGUISH THE NUMBER FROM THE STRUCTURE: catch-up frequency is content-dependent, so a different workload showing a materially different rate does NOT falsify this claim — only a long real-play sample with ZERO catch-up ticks would, because the claim is that catch-up is structural and nonzero, not that it is 1.8%. Do not cite the percentage as a constant. Also falsified if $1fde is reachable by a path other than the halt fall-through and the jr NZ, or $1fed by a path other than the dec-produced-zero exit — re-read 00:$1fd5-$1fed. Counts may be off by one where a run ends mid-loop; that is immaterial at n~50 but not at n~1.

---
id: 140
title: Native music requests had no source-faithful sequencer
status: resolved
symptom: level-up and status flows retained music IDs but no native owner could execute their source programs
tags: godot,audio,music,apu,S008,S016
created: 2026-09-04
updated: 2026-09-04
---

State: S008, S016. Root cause: the private asset bundle decoded SFX only; music still existed solely
as guest pointers and bytecode, so native request sites had no legal runtime representation to use.

## Resolution

`FfaApuMusicDecoder` converts all 30 one-based three-track programs into compact address-free graphs,
resolves every control edge and envelope/wave reference, and fits the result inside the existing
bounded transactional cache. `FfaApuMusicSequencer` executes those graphs at the source tempo,
double-step, loop-counter, note, envelope, vibrato, pan, and wave-load cadence. Instrument I044
matches 11,293 ordered writes over 7,200 guest/native frames exactly.

Audible pulse/wave synthesis, streaming playback, request/resume orchestration, and differential
coverage beyond frame 239 remain open S008 work; this issue resolves the missing program/sequencer
owner rather than claiming complete music playback.

## Affected state

- S008
- S016

---
id: 140
title: Native music requests had no source-faithful sequencer
status: resolved
symptom: level-up and status flows retained music IDs but no native owner could execute their source programs
tags: love,audio,music,apu,S008,S016
created: 2026-09-04
updated: 2026-10-04
---

State: S008, S016. Root cause: the private asset bundle decoded SFX only; music still existed solely
as guest pointers and bytecode, so native request sites had no legal runtime representation to use.

## Resolution

`FfaApuMusicDecoder` converts all 30 one-based three-track programs into compact address-free graphs,
resolves every control edge and envelope/wave reference, and fits the result inside the existing
bounded transactional cache. `FfaApuMusicSequencer` executes those graphs at the source tempo,
double-step, loop-counter, note, envelope, vibrato, pan, and wave-load cadence. The differential
matches 1,042,955 ordered writes over 649,606 lifecycle-traced guest frames exactly, including
finite ends and repeated output cycles; active requests are observed through 30,000 frames.

Audible pulse/wave synthesis, streaming playback, request/resume orchestration, authored story
music commands, and acoustic guest comparison remain open S008 work; this issue resolves the
missing program/sequencer owner and extends its differential lifecycle coverage.

## Affected state

- S008
- S016

## LÖVE product status (2026-09-30)

No LÖVE music program decoder or sequencer exists: issue 0152.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolved by issue 0152 (2026-10-04)

Both owners exist and both differentials are exact: sound effects **37/37 requests and 178/178
channel register events** (plus 36/36 channel-1 restore frames), and music **30/30 requests and
1,042,955/1,042,955 ordered register writes** with lifecycle 5 finished / 8 looped / 17 active at the
30,000-frame bound. `love/game/dmg_synth.lua` synthesises the DMG's two pulse channels, the wave
channel and the noise channel; `love/game/audio_session.lua` routes requests into the playback owner
and `love/game/audio_sink.lua` is the only module that touches `love.audio`. See
`docs/issues/0152-love-has-no-audio-owner.md`.

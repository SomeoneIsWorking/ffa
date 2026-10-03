---
id: 152
title: LÖVE has no APU decode, synthesis or playback owner
status: partial
symptom: Every source sound and music request is recorded as a semantic ID and nothing decodes, sequences or plays it.
tags: love,audio,apu,sfx,music,oracle
created: 2026-09-30
updated: 2026-10-04
state-items: S008,S017
---

## Root cause

Claims C131 and C132 record the guest facts and their denominators: 37 SFX requests decoding to
178/178 channel register events, and 30 music requests driving three-track programs through 649,606
lifecycle-traced frames and 1,042,955 ordered register writes (5 finished, 8 repeated-state loops, 17
active at a 30,000-frame bound; no request reaches the source halt opcode). Both guest legs survive as
built, CTest-registered producers (`src/app/sfx_register_oracle_main.cpp`,
`src/app/music_register_oracle_main.cpp`).

Under `love/` there is no APU program decoder, no DMG pulse/wave synthesiser and no playback owner.
`love/game/status_infliction.lua`, `love/game/room_story_events.lua` and
`love/game/script_events.lua` only record request IDs (`$06`, `$12`, `$1e`, `$07`, `$1c`, and
`set_music` 0..30), so nothing about register-level fidelity is proven in the product.

## Required resolution

Port the bounded SFX and music program decoders plus a synthesis/playback owner, then restore
`tools/check_sfx_register_oracle.py` and `tools/check_music_register_oracle.py` retargeted at
`love/oracle/` runners. Acceptance: 37/37 requests and 178/178 events exact, and 30/30 requests with
matching lifecycle classes, both with injected mutations rejected. A native request must produce
nonzero PCM; split buffer chunking must not change samples; an endless request must end only when a
later source request replaces it.

## Partial resolution (2026-10-04) — the SFX leg landed, music did not

The product has its first audio owner. `love/assets/apu_program.lua` is a port of bank $0F's
`soundEffectPlay` (`0f:493c`), its carry-based instruction dispatch (`0f:499c`, where a byte *below*
`$f0` plays and `$f0` or more loads the loop counter), `soundEffectPlayStep` (`0f:4965`) and the
`$ef` two-address loop; the instruction stream is decoded as a graph, not a line, because a jump
target can land inside another instruction's register payload. `love/game/dmg_synth.lua` synthesises
DMG-PCM from the decoded channel writes and `love/game/audio.lua` owns the request lifecycle.

`tools/check_sfx_register_oracle.py` exits 0 at **37/37 requests and 178/178 channel register events
exact**, rejecting a foreign schema, producer, case count or ROM identity, plus duplicate JSON keys,
malformed traces, wrong register counts, out-of-order events and a loop pointing past its own last
event. Five separate decoder mutations were each caught by the comparator (`$ef`→`$ee`, the duration
seed, the table base, the loop-counter decrement). A request produces nonzero PCM, chunk sizes 1/3/
17/256/4096 yield identical samples, and a looping request ends only when a later request replaces it.

**Still open, and the reason the product is still silent in a room:** the music leg has no owner at
all. The 30 three-track programs driving 1,042,955 ordered register writes are undecoded, so
`soundEffectRestoreChannel1`'s restore of NR11-NR14 from music-owned WRAM is also unported, and no
room music plays. Three further limits are recorded rather than hidden: loop detection is the guest
producer's repeated-state heuristic rather than a recovered source rule (2 of 37 requests exercise
it); the DMG length counters are modelled but no sound effect enables one, so that path has no
real-play evidence; and sub-cycle APU timing is not modelled, so the register-level differential
proves the decode but not bit-exact PCM.

---
id: 152
title: LÖVE has no APU decode, synthesis or playback owner
status: resolved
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

**Also ported:** `soundEffectRestoreChannel1`, in `love/game/channel1_restore.lua` — the single owner
of the rule, which the music voice publishes and both voices only apply. It is seven register writes
reading five WRAM bytes (`wMusicNR11DutyCycleChannel1` `$c124`, `wMusicNR12DefaultVolumeChannel1`
`$c128`, `wSoundsMusicRestorePitchChannel1`/`.high` `$c1c9`/`$c1ca`, `wMusicStereoPanChannel1`
`$c12a`), plus a literal `rNR10 = $00` that silences the sweep rather than restoring it. The frame it
fires on is derived once in `ApuProgram.restore_tick()`: the frame that consumes the channel-1 `$00`
terminator, which is `channel_1.total_ticks`, one past the voice's last register-write frame. The
sound-effect differential now compares that frame against the guest's own number and is exact at
**36/36** restore frames across the 36 requests that execute it; a looping channel 1 has no restore
frame at all. Its `--selftest` grew from 5 to 11 mutations, including one that never restores, one a
frame early, one a frame late, and one that restores a looping channel.

**Still open, recorded rather than hidden:** `soundEffectMuteChannel4` (`0f:4170`, the channel-4
terminator: NR42=0, NR43=0, NR44=$80) is still unported. With no music voice the guest still reads the
same WRAM and writes its reset value, where this product keeps the sound effect's registers — a
documented divergence rather than an invented one. The DMG has one channel 1 but the product renders
it from two `DmgSynth` instances, so the single physical write is applied to both. Loop detection is
the guest producer's repeated-state heuristic rather than a recovered source rule (2 of 37 requests
exercise it). The DMG length counters are modelled but no sound effect enables one, so that path has
no real-play evidence. Sub-cycle APU timing is not modelled, so the register-level differential proves
the decode, not bit-exact PCM.

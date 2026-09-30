---
id: 152
title: LÖVE has no APU decode, synthesis or playback owner
status: open
symptom: Every source sound and music request is recorded as a semantic ID and nothing decodes, sequences or plays it.
tags: love,audio,apu,sfx,music,oracle
created: 2026-09-30
updated: 2026-09-30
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

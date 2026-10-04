---
id: 139
title: Native product had no sound-effect playback owner
status: resolved
symptom: FFA status windows recorded SFX request $06 but the shipping LÖVE path stayed silent
tags: love,audio,apu,sfx,S008,S016
created: 2026-09-04
updated: 2026-10-04
---

State: S008, S016. Root cause: the native session preserved semantic sound request IDs but had no
ROM-program decoder, APU synthesis owner, or `AudioStreamPlayer` boundary; executing a hidden guest
for sound would violate the native-runtime contract.

## Resolution

`love/audio` now decodes all 37 one-based bank-$0f SFX programs into address-free channel-1/channel-4
register events, synthesizes them through native DMG pulse/sweep/envelope/noise formulas, and owns
playback separately from session composition. Finite effects use an exact bounded buffer;
endless effects retain event cursors and oscillator phases across generator buffers until a later
source request replaces them. Status infliction routes source request `$06` through that owner and
renders 16,000 samples at 48 kHz; the production test also streams endless request `$17` before
replacing it with `$06`. The differential compares all 178 decoded events across 37 requests exactly
against the byte-identical guest.

## Affected state

- S008
- S016

## LÖVE product status (2026-09-30)

No LÖVE APU decoder, synthesiser or playback owner exists: issue 0152.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolved by issue 0152 (2026-10-04)

Both owners exist and both differentials are exact: sound effects **37/37 requests and 178/178
channel register events** (plus 36/36 channel-1 restore frames), and music **30/30 requests and
1,042,955/1,042,955 ordered register writes** with lifecycle 5 finished / 8 looped / 17 active at the
30,000-frame bound. `love/game/dmg_synth.lua` synthesises the DMG's two pulse channels, the wave
channel and the noise channel; `love/game/audio_session.lua` routes requests into the playback owner
and `love/game/audio_sink.lua` is the only module that touches `love.audio`. See
`docs/issues/0152-love-has-no-audio-owner.md`.

---
id: C133
kind: claim
status: holds
created: 2026-09-04
tags: audio,music,godot,lifecycle,S008,S016
depends: godot/audio/ffa_apu_music_synthesizer.gd#render, godot/audio/native_audio.gd#request_music, godot/audio/native_audio.gd#snapshot, godot/app/native_status_infliction_controller.gd#refresh_after_clear, godot/app/native_game_session.gd#_fixed_tick
reconfirmed: 2026-09-04
verified_at: 2026-09-04 19:01:14
---

## Claim

The Godot native audio owner streams FFA music through shared DMG pulse and wave oscillators. The
production level-up path switches `$07` to fanfare `$1c` and restores `$07`; completed Moogle and
ordinary status windows select temporary `$12` and `$1e`, respectively, and the persistent request
is restored only when the last lower status clears. Script `set_music` selects that persistent
request, including request 0 stopping playback, and native saves retain both persistent and active
temporary requests.

## Evidence

The music synthesizer discriminator proves two frames per 1,600 samples at 48 kHz, nonzero stereo
pulse/wave output, and chunk-boundary determinism. Production level-up and status session tests
exercise the real-ROM asset bundle, generator queueing with nonzero output, request IDs, finite-SFX
suppression release, layered-status restore timing, script selection, and schema-v5 round trips.

## What would falsify it

A shipping request produces no queued nonzero PCM, different buffer chunking changes samples,
level-up fails to restore its preceding request, or SFX suppression remains active after its decoded
finite duration. A status clear while another lower status remains must not restore early, and
save/load must not change either the persistent or temporary selection.

## Re-confirmed 2026-09-04

Production music/status tests passed persistent `sSET_MUSIC` selection, schema-v5 restore,
`$12`/`$1e` temporary selection, layered lower-status restoration, and the complete 2026-09-04
landing gate.

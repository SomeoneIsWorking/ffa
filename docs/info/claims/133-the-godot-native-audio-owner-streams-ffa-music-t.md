---
id: C133
kind: claim
status: holds
created: 2026-09-04
tags: audio,music,godot,lifecycle,S008,S016
depends: godot/audio/ffa_apu_music_synthesizer.gd#render, godot/audio/native_audio.gd#request_music, godot/app/native_game_session.gd#_fixed_tick
---

## Claim

The Godot native audio owner streams FFA music through shared DMG pulse and wave oscillators. The
production level-up path switches `$07` to fanfare `$1c` and restores `$07`; completed Moogle and
ordinary status windows select `$12` and `$1e`, respectively, and Moogle clearing restores the
preceding selection.

## Evidence

The music synthesizer discriminator proves two frames per 1,600 samples at 48 kHz, nonzero stereo
pulse/wave output, and chunk-boundary determinism. Production level-up and status session tests
exercise the real-ROM asset bundle, generator queueing with nonzero output, request IDs, finite-SFX
suppression release, and restore transitions.

## What would falsify it

A shipping request produces no queued nonzero PCM, different buffer chunking changes samples,
level-up fails to restore its preceding request, Moogle clearing fails to restore, or SFX suppression
remains active after its decoded finite duration.

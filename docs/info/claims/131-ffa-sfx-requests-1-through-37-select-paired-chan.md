---
id: C131
kind: claim
status: holds
created: 2026-09-04
tags: audio,sfx,apu
depends: godot/audio/ffa_apu_sfx_decoder.gd#decode, src/app/sfx_register_oracle_main.cpp#observe_request
---

## Claim

FFA SFX requests 1 through 37 select paired channel-1/channel-4 bytecode programs whose decoded duration and register-event streams total 178 events, with explicit finite termination or source loops.

## Evidence

Instrument I043 runs soundEffectPlay/soundEffectPlayStep from the byte-identical supplied ROM and matches every decoded event and loop boundary against the shipping Godot decoder.

## What would falsify it

Any supplied-ROM request produces a different register byte, event tick, termination tick, or loop span than the Godot decoder, or the shipping decoder/playback stops consuming the validated private bundle.

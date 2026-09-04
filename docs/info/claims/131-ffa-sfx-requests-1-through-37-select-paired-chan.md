---
id: C131
kind: claim
status: holds
created: 2026-09-04
tags: audio,sfx,apu
depends: godot/audio/ffa_apu_sfx_decoder.gd#decode, godot/audio/ffa_apu_sfx_stream.gd#render, godot/audio/native_audio.gd#request_sfx, src/app/sfx_register_oracle_main.cpp#observe_request
reconfirmed: 2026-09-04
verified_at: 2026-09-04 19:18:32
---

## Claim

FFA SFX requests 1 through 37 select paired channel-1/channel-4 bytecode programs whose decoded
duration and register-event streams total 178 events, with explicit finite termination or source
loops. The native audio owner renders finite programs to their exact duration and streams endless
programs with buffer-independent event cursors until another source request replaces them.

## Evidence

Instrument I043 runs soundEffectPlay/soundEffectPlayStep from the byte-identical supplied ROM and
matches every decoded event and loop boundary against the shipping Godot decoder. The synthesizer
discriminator concatenates split finite and endless stream buffers and matches each sample against
the same bounded renderer; the production session streams endless request `$17` and replaces it
with finite request `$06`.

## What would falsify it

Any supplied-ROM request produces a different register byte, event tick, termination tick, or loop
span than the Godot decoder; split buffers change native samples; or an endless production request
stops without a replacing request or continues after one.

## Re-confirmed 2026-09-04

The complete 2026-09-04 landing gate passed after split-buffer sample identity and production
endless-request replacement checks.

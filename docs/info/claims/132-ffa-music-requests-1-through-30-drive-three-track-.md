---
id: C132
kind: claim
status: holds
created: 2026-09-04
tags: audio,music,apu
depends: godot/audio/ffa_apu_music_decoder.gd#decode, godot/audio/ffa_apu_music_sequencer.gd#tick_frame, src/app/music_register_oracle_main.cpp#observe_request
---

## Claim

FFA music requests 1 through 30 select three-track channel-2/channel-1/channel-3 programs. The
shipping decoder and sequencer reproduce the guest's ordered DMG register writes for the first 240
frames of every request: 7,200/7,200 frames and 11,293 writes in total.

## Evidence

Instrument I044 initializes the byte-identical guest sound engine for each request and compares its
named pulse/wave/pan writes frame by frame with the address-free Godot graph executor.

## What would falsify it

Any request/frame produces a different ordered register write, the native graph retains a guest
address or ROM slice, or a shipping change bypasses the validated decoded bundle.

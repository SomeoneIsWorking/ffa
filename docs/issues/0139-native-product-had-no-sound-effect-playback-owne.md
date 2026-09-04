---
id: 139
title: Native product had no sound-effect playback owner
status: resolved
symptom: FFA status windows recorded SFX request $06 but the shipping Godot scene stayed silent
tags: godot,audio,apu,sfx,S008,S016
created: 2026-09-04
updated: 2026-09-04
---

State: S008, S016. Root cause: the native session preserved semantic sound request IDs but had no
ROM-program decoder, APU synthesis owner, or `AudioStreamPlayer` boundary; executing a hidden guest
for sound would violate the native-runtime contract.

## Resolution

`godot/audio` now decodes all 37 one-based bank-$0f SFX programs into address-free channel-1/channel-4
register events, synthesizes them through native DMG pulse/sweep/envelope/noise formulas, and owns
Godot playback separately from session composition. Finite effects use an exact bounded buffer;
endless effects retain event cursors and oscillator phases across generator buffers until a later
source request replaces them. Status infliction routes source request `$06` through that owner and
renders 16,000 samples at 48 kHz; the production test also streams endless request `$17` before
replacing it with `$06`. Instrument I043 compares all 178 decoded events across 37 requests exactly
against the byte-identical guest.

## Affected state

- S008
- S016

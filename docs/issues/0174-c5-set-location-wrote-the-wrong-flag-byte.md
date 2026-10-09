---
id: 174
title: $C5 SetLocation wrote the wrong script flag byte
status: resolved
symptom: Entering a Topple house left the location bits of flag byte $0E at 0 and set bits of byte $01 instead, so the interiors' location-return scripts read the wrong location.
tags: love,room,scripts,flags
created: 2026-10-09
updated: 2026-10-09
state-items: S007
---

## Reproduction

Walk into Topple's inn through script_02a8 and read `progression.script_flags[0x0E + 1]`: the guest
holds location 12 in its low six bits; the LÖVE session left it 0 and set bits of byte `$01`.

## Cause

`love/game/script_events.lua` based `$C5`'s six location flags at index 15. The guest's
`scriptOpCodeSetLocation` writes the low six bits of wScriptFlags0E (`$d7d4`); with flag index =
byte * 8 + (7 - bit), bit 0 of byte `$0E` is index `$0E * 8 + 7`.

## Resolution

`LOCATION_FLAG_BASE = 0x0E * 8 + 7`.

## Tests

- `love/game/room_story_opcode_selftest.lua:check_set_location_flags` asserts flags `$77..$72` and
  byte `$0E` = `$2A` for location 42.
- `love/app/topple_interiors_selftest.lua` fails on the old base at "$C5 must set location 12".

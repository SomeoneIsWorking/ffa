---
id: 144
title: LÖVE room scripts stop at setup prefixes
status: investigating
symptom: Room entry only executes NPC setup; source story opcodes such as sSET_MUSIC and sMSG remain an explicit unsupported boundary, so natural room dialogue cannot begin.
tags: love,room,story,scripts,S017
created: 2026-09-12
updated: 2026-09-12
state-items: S017
---

## Root cause

`love/assets/room_setup_program.lua` correctly owns the bounded `sIF_FLAGS`, flag-write, and NPC
setup prefix needed for roster construction, but it deliberately stops at the first non-setup opcode.
The entry-script corpus reaches `sCALL` in 18 rooms, player-motion opcode `$80` in 18 rooms, and
`sSET_MUSIC` in two rooms. Room entry is therefore not a message-only extension: source trigger
discovery and the nested script/control-flow lifecycle must be ported before a room message can be
claimed naturally reachable.

## What was tried / dead ends

Decoding only `sSET_MUSIC` would make two room requests observable but would not execute source
calls, motion, or any reachable `sMSG` path. That would be a misleading partial script runner, so
the setup parser remains bounded to its current responsibility until the story runner has its own
complete trigger and control-flow contract.

## Resolution

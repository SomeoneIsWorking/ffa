---
id: 191
title: Everything after a loop was missing from every story script
status: resolved
symptom: Walking onto the gangway at x 106 between the snowfield and the upland stopped the game with "room story flag branch target is unavailable"; stories with a loop ended early without a word.
tags: love,scripts,rooms,S005
created: 2026-12-23
updated: 2026-12-23
state-items: S005
---

## Reproduction

In map $00 walk north from x 106, z 24. script_04b0 runs on the way; its flag branch jumps to its last sEND.

## Cause

`love/assets/room_story_program.lua` stopped decoding at the first sEND, also when that sEND closed an sLOOP, and
`love/game/room_story_runner.lua` left the script when the last pass was over. The original reads on: scriptOpCodeEND
($3297) at zero passes left calls getNextScriptInstruction ($32EF). About 90 loops in the scripts lost what follows
them: a partner leaving, flags, bosses, rewards. Seven branches pointed into the missing part and stopped the game.

## Resolution

- The decoder counts open loops; only an sEND outside any loop ends a program. All scripts decode.
- The runner keeps a stack of loops for a call frame, as script_0536 nests them, and reads on after the last pass.
- `room_story_opcode_selftest` runs a nested loop with an operation after it.

## Open

Scripts now read further and so meet operations that are not ported ($af, $fe, $c9, $84-$8a, $9c, $de, $dc and rarer
ones). They stop by name where they are reached, as before; none lies in an overworld entry or exit script.

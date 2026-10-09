---
id: 144
title: LÖVE room scripts stop at setup prefixes
status: resolved
symptom: Room entry executes only a subset of the source story suffix; player-step, chocobo-form, fade, and screen-shake operations remain explicit boundaries, so complete natural dialogue coverage is not established.
tags: love,room,story,scripts,S017
created: 2026-09-12
updated: 2026-10-09
state-items: S017
---

## Root cause

`love/assets/room_setup_program.lua` owns the bounded `sIF_FLAGS`, flag-write, and NPC setup prefix
needed for roster construction. The entry-script corpus also uses the same `$FC`/`$FD` NPC table and
column operations inside room-entry story paths; accepting their bytes without applying their table
selection, source placement, object allocation, and live-runtime effects would leave the story state
divergent. Room entry is therefore not a message-only extension: source trigger discovery and the
nested script/control-flow lifecycle must be ported together.

The map-$00 table itself does not store three separate words per room. Its one source script index
is a contiguous family: entry is `N`, exit is `N+1`, and all-enemies-defeated is `N+2`, matching
bank00 `$2460-$24c6`. `love/assets/map00_room_scripts.lua` now retains all three indices and source
pointers; entry setup and the supported room-entry story suffix are evaluated today. The suffix starts
at the pc the prefix's control flow hands over, one of the record's `story_entries` (issue 0167).

## What was tried / dead ends

Decoding only `sSET_MUSIC` would make two room requests observable but would not execute source
calls, motion, or any reachable `sMSG` path. The implementation therefore keeps setup ownership
separate from a story decoder and runner, with each unsupported operation remaining explicit.

## Resolution
The bounded story suffix is now decoded by `love/assets/room_story_program.lua`. It follows source
`sCALL` targets into a source-keyed program set and retains `sMSG`, trigger, flag, music, SFX, and
delay operands, stopping with an explicit unsupported boundary rather than treating unknown bytes
as terminators. `love/assets/map00_room_scripts.lua` exposes that decoded set alongside the setup
prefix. The decoder remains source data only; runtime execution is now composed separately below,
with unsupported operations still open.
`love/game/room_story_runner.lua` and `love/game/room_story_session.lua` now execute the supported
suffix operations on room activation, including source trigger predicates, calls, flag/music effects,
delays, message acknowledgement, and the `$80` player step. The session blocks gameplay while active; unsupported source
operations fail explicitly. The real map-$00 corpus contains 21 story roots and 41 recursively
discovered call programs; `sPLAYER_CURE_STATUS` (`$c2`) and the source `$FC`/`$FD` NPC table/spawn
operations are now handled through their shared status and room lifecycle owners. `$B0` room-tile
mutation is decoded with its three source operands and applied through `RoomArtRuntime`'s copy-on-write
source-room view, which invalidates the static textured-ground cache while leaving the native authored
collision owner unchanged. `$80` advances the shared fixed-step simulation to the next source 8-pixel
boundary and completes blocked moves as a source action. `$a0`/`$a1` now perform Chocobo/Chocobot
conversion through the player-form owner, including the nearest-8-pixel snap, source collision
classes, combat suppression, and decoded form tile-order pages. `$bd` fade-to-black, `$bf` flash, and
`$fb` screen shake now have source-timed LÖVE presentation owners. `$ba` special effects are ported
(below); `$f3` instant room loads remain an explicit boundary.
Room music is currently recorded as a semantic request, not played.

## Resolution (2026-10-04) — opcode coverage measured against the guest's own dispatch table

The denominator is counted, not estimated: `scriptOpcodeTable` is 256 words at bank02 `$4576`, indexed
`opcode * 2` by `getScriptOpcodeFunction` at `$4567`. `tools/check_room_script_opcodes.py` reads those
bytes out of the ROM and cross-checks every entry against `rom.sym`.

| | before | after |
| --- | --- | --- |
| ported and executing | **22 / 256** | **113 / 256** |
| reached by the real corpus | 22 | **34** |
| programs decoded | 1388 | **1443** |
| instructions decoded | 3591 | **4037** |

The 113 decompose honestly, and the selftest asserts all three counts so the headline cannot drift:
**48** are the guest's `scriptOpCodeNOP`, **27** are `scriptOpCodeFullHealDummyFA`, and **38** are
individually ported operations — so **43 opcode values are new ports**.

Ported, each cited to `bank00.asm`: `give_money` `$3A47`, `take_money` `$3A6A`, `give_xp` `$3A05` (16-bit
LE operand), `give_item` `$3AA0`, `remove_item` `$3B2F`, `give_magic` `$3AB2`, `remove_magic` `$3B3A`,
`give_equipment` `$3AC4`, `remove_equipment` `$3B45`, `give_status` `$399B`, `set_location_flags` `$3B66`,
`rng` `$39B2`, `full_heal` `$3947` and `full_mana` `$3960` over 26 aliases, `loop` `$332F` with the count
and the byte `$3335` steps over, and `halt` `$3A9B`. Money saturation, the XP cap and the capacity and
insufficient-money flags stayed in the existing `love/game/script_events.lua` rather than being
duplicated.

One pre-existing line was corrected while measuring: `delay`'s operand `0` was 65536 frames, because
`$3BFD` zeroes H before `timerNew` and the product was reading the untouched register. It is now zero
frames. No real script uses it, so nothing observable changed — but it was a four-and-a-half-minute room
freeze waiting to happen.

**The bug that mattered came out of this work.** Porting `$C7 rng` exposed that every FFA script flag
index in the product meant the wrong bit — see issue 0154. `Progression` mapped flag N to bit `N % 8`,
while `getScriptFlag` derives the bit from the complement of the flag number, so all 128 were
bit-inverted. The byte-level oracle could not see it because bytes round-trip either way.

## Resolution (2026-10-08) — `$BA` scriptOpCodeCreateEffect

`$BA` (bank00 `$0EB2`) is ported, with three operand bytes A = effect frame, E = column, D = row.
`love/game/room_story_special_effect.lua` owns the opcode's two states. specialEffectInit (`$0ECE`)
places the anchor where createObject puts it, at `((E+1)*8, (D+2)*8)` object pixels, and launches
through `AttackRuntime:begin_special_effect`. That is bank01 call_01_5db6: wFireHomingTarget,
playerAttackDestroy, stream 0 and call_01_5c9f. specialEffectAnimate (`$0EEF`) runs one dispatcher
pass per frame and lets the runner advance only on a zero-survivor pass. The effect uses the player's
own seven-slot table because the guest shares `wAttackFrameFunctions`. `love/game/active_attack.lua`
gains function state 07 (attackObjectFunction07 `$5BF1`), which:

- places records relative to the anchor;
- reads only control bit 3, the `+$10` follow-up launched before the record is placed;
- ignores a blocked move;
- runs playerAttackDestroy on the terminator.

During a script, wMainGameStateFlags bits 2/3 are set, so the pass makes no tile query and no NPC
scan.

The ROM's frame `$10` chains to `$20` and then to `$30`, because record 0 of `$20` carries control
`$58`. Frame `$10`'s terminator ends the effect, which holds the script for 29 passes.
`love/game/room_story_special_effect_selftest.lua` proves this with the ROM's frames through the
shipping decoder, runner and table. Room (7,3)'s entry story, root `$38FB6`, now decodes to `end` in
the root and all six called programs.

Measured with `tools/check_room_script_opcodes.py`: **186 / 256** execute, 53 of them reached by the
real corpus, over 4875 instructions in 1470 programs. **511** programs stop across 27 distinct
opcodes, down from 519. The individually ported count is 39.

## Still refusing, by name

67 opcodes refuse with `opcode $xx at $yyyy is not ported (guest handler $hhhh)`;
`tools/check_room_script_opcodes.py` prints the whole list by guest routine. The largest blocks are
doors `$E0-$E7`, which need the `wDoorStates` bit plus `getDoorLocationPointers` metatile redraw. The
others are `$EC` RunRoomScript after a load (issue 0169), scrolls `$E8-$EB`, the eight NPC/follower
set-position rows (`$19` … `$99`), and the player-sprite and movement opcodes in `$81-$8F` and
`$A2-$A6`. Room loads `$F3`/`$F4` and `$BC` FadeToNormal are ported (issue 0156).

**289 real programs stop at one of these**, across 27 distinct opcodes (measured 2026-10-09; 511
before the room loads, 328 of them at `$F4`). `$EC` is the largest wall at 85.

`$DC`/`$DD` set `wWindowFlags` bit 1, which `drawText` consults to stop waiting for input. No LÖVE
message owner reads that flag, so the opcode refuses rather than recording a flag nothing reads.

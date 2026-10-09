---
id: 156
title: The poison-gas area stops at an off-world room load
status: open
symptom: Entering map-$00 area (3,8) steps the player in, fades to black and fails at `$F3` LoadRoomInstant at $38f47, so the player is never sent back or poisoned.
tags: love,room,story,scripts,S007,S017
created: 2026-10-08
updated: 2026-10-09
state-items: S007, S017
---

## Reachability

Area (3,8) is authored (issue 0161) but, as in AoM, the New Game spawn does not walk to it: its
region joins the start region only through other maps or warps, which are not built yet.
`love/app/authored_reach_selftest.lua` pins that separation, and
`love/app/room_story_activation_selftest.lua` activates the area directly, which starts this
story. Ticked, the story takes the two steps and the fade, then refuses with "room story flag
branch target is unavailable": the `wScriptFlags0D.7` test at `$38f40` continues at `$38f47` on
both paths, and that is the `$F3` the program decoder stops before.

## Guest behaviour

Entry script `script_03d6` (`0e:4f39`), gated on `!wScriptFlags05.0`:

1. two `$80` player steps forward, `$BD` fade to black, optional `sCALL script_0470` on `wScriptFlags0D.7`;
2. `$F3` load map `$0F` room `$55` at tile (20,0), `$BC` fade to normal, message "AAARGH!! Poison gas!!";
3. `$BD` fade to black, `$F3` load map `$00` room `$28` at tile (11,6), `$BC` fade to normal;
4. `$C4` give status 1 (poison).

`$F3` is `scriptOpCodeLoadRoomInstant` `00:11CE` → bank01 `loadMapInstantSequence` `01:414C`:
operands are map, room byte (`(roomX << 4) | roomY`), tile x, tile y; `showPlayerAtTile` `01:44A5`
places the player at `x = tile_x * 8 + 8`, `y = tile_y * 8 + 16`; `loadMapInstantFinalSetup`
`01:43EE` removes NPC objects and destroys the player attack.

## Plan

- `$F3` with a map-`$00` target relocates the player to that area and tile in the connected world and
  activates the area there; this is the "sent back" leg.
- A load whose map has no authored LÖVE world (here `$0F`, the gas backdrop) does not move the player:
  the session goes offstage — the screen stays dark through `$BC` — until a load returns to map `$00`.
  This is a comparison-baseline delta: the original shows map `$0F` room `$55` behind the message.
- `$BC` FadeToNormal is ported as the inverse of the existing fade owner.

---
id: 172
title: Spike-damage metatiles do not hurt the player
status: resolved
symptom: Walking onto a damage metatile (attribute bit 15 clear, $3000 bits set) costs no HP in the LÖVE session.
tags: love,room,combat,touch
created: 2026-10-09
updated: 2026-12-23
state-items: S007
---

## Guest behaviour

`tileScriptOrSpikeDamage` `00:1700` with attribute bit 15 clear damages the object when
`wMainGameStateFlags` bit 3 is clear, `wPlayerDamagedTimer` is 0, `B` bit 7 is clear (entering, not
leaving), `H` bit 6 is clear, and `C & $F0 == $C0` (the player's `$C9`). The damage is
`((H >> 4) & 3) * wLevel` through `subHP`, then SFX `$0D` and `wPlayerDamagedTimer = $33`.

## Gap

`love/game/room_touch_trigger.lua` already produces the probes and `love/game/room_metatile_attributes.lua`
the word. There is no LÖVE owner for `wPlayerDamagedTimer` or the player's hurt flags `$C1` (`01:4F9E`).

## Proper fix

Give the player's damage timer and hurt flags one owner, shared with enemy contact damage when that lands, then add the damage half
of `00:1700` to `Touch.find`'s caller with a selftest on an authored damage metatile.

## Fix

`love/game/player_hurt.lua` owns `wPlayerDamagedTimer` and the `$C1` class for hits and spikes alike, and
`love/app/player_contact.lua` applies it in the session: `PlayerContact.spikes` reads the level through
`Touch.spike_level`. `love/app/player_contact_selftest.lua` covers the touch, the spike and the death that follows.

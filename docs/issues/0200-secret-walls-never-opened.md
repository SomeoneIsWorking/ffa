---
id: 200
title: Secret walls never opened, and nothing that died ran its script
status: resolved
symptom: A Mattock or a morning star at a secret wall of a cave or castle did nothing. Killing Amanda or the desert cave's stone would not have gone on with the story.
tags: love,npc,scripts,doors,S007,S010
created: 2026-12-23
updated: 2026-12-23
state-items: S007, S010
---

## Cause

FFA keeps an unseen creature in each of its 33 secret walls (NPC types $25-$28). Only element $04 hurts it, which the Mattock and the
morning star have; any other weapon rings on it. When it dies, `destroyNPC` 03:4382 runs the script of its data (01FA-01FD), and that
opens the wall. The remake gave a dead NPC's reward and never ran its script. The scripted player (`tools/play_story.lua`) could not get
out of 09(3,2).

## Fix

`love/app/npc_death_script.lua` runs the script of whatever dies while hostile or struck, from `NpcRuntime:tick`'s deaths. The Mattock's
own button (plan 0195) works on such a wall too. Coming back through one, the player pushes the new keeper out of the room, where there is
no floor; `love/app/object_touch.lua` refused that and the game stopped, and now lets it go. `love/app/secret_wall_selftest.lua` covers
all of it at 09(3,2).

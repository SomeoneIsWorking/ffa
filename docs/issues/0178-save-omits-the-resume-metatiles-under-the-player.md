---
id: 178
title: The save omits the two resume metatiles under the player
status: resolved
symptom: A tile changed under the player (a dug rock, a cut bush) comes back on load, and the player can stand inside a closed gate after a load.
tags: love,save,room,S007
created: 2026-10-09
updated: 2026-12-23
state-items: S007
---

## Guest behaviour

getGraphicsAndMusicState `02:7735` stores the metatiles at (E/2, (D+1)/2) and ((E+1)/2, (D+1)/2)
in the resume record, and loadSRAMCreateInitScript `02:7A7F` writes them back with two `$B0`
setRoomTile ops before the doorway check (0171).

## Port

The save's text holds the two metatiles (`resume_tiles`), the form, the song and both names as optional fields, so V4
saves without them still load. `love/app/save_resume.lua` runs them back in the guest's order, with the companion
.followerInitArgs `02:7406` names from the script flags; `love/app/save_resume_selftest.lua` checks each, the boat on
its water included.

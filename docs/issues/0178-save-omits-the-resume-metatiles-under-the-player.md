---
id: 178
title: The save omits the two resume metatiles under the player
status: open
symptom: A tile changed under the player (a dug rock, a cut bush) comes back on load, and the player can stand inside a closed gate after a load.
tags: love,save,room,S007
created: 2026-10-09
updated: 2026-10-09
state-items: S007
---

## Guest behaviour

getGraphicsAndMusicState `02:7735` stores the metatiles at (E/2, (D+1)/2) and ((E+1)/2, (D+1)/2)
in the resume record, and loadSRAMCreateInitScript `02:7A7F` writes them back with two `$B0`
setRoomTile ops before the doorway check (0171).

## Port

`SaveCodec` V4 stores the position only. The load redraws the room from the ROM, so the two cells
revert. Porting the restore needs a codec version with the two bytes and a `$B0` write through
`love/game/room_tile_mutation.lua` after the room install.

---
id: 208
title: A save made on the threshold of a north door loaded in a shut door
status: resolved
symptom: Saving right after coming into a room by its north door, then loading, left the hero standing in the closed door; only the way back north was open.
tags: love,save,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Found by the story player. FFA opens the door a loaded player stands in, by a table of places in doorways (02:7AED). Coming south
through a door, the remake's hero stands for a moment on the very line between the two rooms, which FFA's table does not hold because
its scroll sets nobody down there. `love/game/room_door.lua` now counts that line as the north doorway.
`love/app/room_door_selftest.lua` covers it.

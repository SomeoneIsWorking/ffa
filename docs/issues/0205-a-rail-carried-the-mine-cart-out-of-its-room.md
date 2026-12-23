---
id: 205
title: A rail carried the mine cart out of its room
status: resolved
symptom: The cart that waits in the west doorway of the dwarfs' cave (0A(5,5)) rolled out of the room by itself and was gone.
tags: love,npc,S006
created: 2026-12-24
updated: 2026-12-24
state-items: S006
---

Found by the story player. The cart is one of FFA's people, and it stands on the rail in the doorway. FFA carries people with the
same mover that walks them (processPhysicsForObject), which stops whatever reaches the edge of the room's picture. The remake's
carried people (`love/game/npc_slide.lua`) asked only for walls and floors, and the doorway has neither.

They now stop at the edge as in FFA. `love/app/player_slide_selftest.lua` covers it.

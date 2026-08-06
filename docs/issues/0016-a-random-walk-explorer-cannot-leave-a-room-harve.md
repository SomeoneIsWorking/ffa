---
id: 16
title: A random-walk explorer cannot leave a room; harvested rooms can be transients
status: resolved
symptom: 150,000 frames of random-direction wandering never left the one-room house it started in; and a room captured during a transition matched the ROM at 28/80 while settled rooms matched 80/80
tags: tooling,harvest
created: 2026-08-06
updated: 2026-08-06
---

**Two separate faults in the room harvester.**

1. **Random walk cannot find an exit.** Exits are single tiles on a room edge. Changing direction randomly walks off the door column and never returns — measured at 150k frames with zero rooms gained. A LAWNMOWER (sweep vertically, step sideways, reverse every 8 columns) found 8 rooms across 4 maps in a fraction of that.

2. **Mid-transition samples are fiction.** The room registers name the DESTINATION while wRoomTiles still holds the OLD grid, so a single sample there records a room that never existed. Fixed by requiring the room identity AND its 80 tiles to be unchanged for 4 consecutive samples. That removed the 28/80 outlier and left 7/7 exact.

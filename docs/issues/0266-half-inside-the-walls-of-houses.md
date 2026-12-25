---
id: 266
title: In a town the hero stands half inside the side wall of a house
status: open
symptom: Walking against the side of a taller house cuts the hero down the middle, with loose bits of outline on the wall.
tags: love,render,stage,towns
created: 2026-12-25
updated: 2026-12-25
state-items: S005
---

# 0266: In a town the hero stands half inside the side wall of a house

Found by playing by hand. Keys are `tools/live_play.py` words, from the scripted player's saves; pictures lie in `scratch/screenshots/live-first-half/` (not in git).

Jadd, 0E (0,3): save 26, talk with Lester, then `up:120 left:60` ends at tile (4.0,5.5) and `right:120` at (8.9,5.5); both times about half of
the hero is behind the house's side, and scraps of outline float on it (`houses.png`). Seen only once, and so less sure: in 0E (5,3) tile
(6.5,5.0), save 23, a thatched roof hides his head as he comes out of the house by the door.

0202 mended this for the walls of rooms; the houses of towns still reach into the cell the hero may stand in.

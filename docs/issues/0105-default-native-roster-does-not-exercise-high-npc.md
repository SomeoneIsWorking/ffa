---
id: 105
title: Default native roster did not exercise high NPC action families
status: resolved
symptom: The shipping Godot scene supported $90-$9f and $b0-$bf, but its four authored Rabite/Goblin actors could not select either family
tags: native-game,actors,behavior,godot,ffa
created: 2026-08-30
updated: 2026-08-30
state-items: S016
---

Root cause: `data/diorama/native-actors.txt` predated the two high-family ports and contained no
NPC_DATA type whose behavior selectors use rows `$12/$13` or `$16/$17`. The smallest source-backed
representative roster is Jellyfish `$14` plus Swampman `$15`; no NPC_DATA row reaches both families.

### Resolution (2026-08-30)
Resolved by adding source-backed Jellyfish `$14` and Swampman `$15` placements after correcting two
prerequisite root causes: spawn speed now comes from stat row `+0`, and `$5499` receives explicit
room-local source bytes while translating occupancy probes into the actor's authored room. Real-ROM
tests prove rows `$12/$16`, actions `$90/$b0`, speeds 9/10, allowed phase-zero advancement, and
collision-low-nibble clearing. The roster now converts authoritative gameplay position to local
bytes before the actor applies private `$80` toggles, preventing presentation offsets from wrapping
through a neighboring authored room. The prerequisite defects are recorded independently as issues
#107 and #108; the per-tile OAM X-flip correction is issue #106. Live action-by-action oracle parity
remains an S016/frontier gap.

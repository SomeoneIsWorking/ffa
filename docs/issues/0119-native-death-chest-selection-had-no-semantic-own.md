---
id: 119
title: Native death chest selection had no semantic owner
status: resolved
symptom: A successful FFA NPC death chest roll stops at drop_roll_hit and cannot select the matching chest slot or open-script buffer.
tags: godot,npc,death,chest,script,S010,S016
created: 2026-08-30
updated: 2026-08-30
---

## Root cause

The native death-reward transaction intentionally ended before bank03 `processNpcDeath` scanned
the three current room spawn types, defaulted an unmatched actor to slot zero, rejected a zero
chest-script index, and selected chest actor `$0c..$0e` plus the matching dynamic open-script slot.
No bounded semantic owner represented that conversion.

## Evidence target

Port and test the pure bank03:`$483e-$48b4` selection/conversion rule without inventing production
room spawn types. Keep authored-room spawn-slot provisioning and interactive chest script execution
as explicit integration dependencies.

### Resolution (2026-08-30)
Added FfaDeathChestConversion as the bounded semantic owner for the three-slot scan, first-match/default-zero selection, zero-script refusal, chest actor mapping, open-script slot, and position transfer. Its focused Godot self-test passes 9 checks. Production conversion remains blocked on room-local spawn-type provisioning and interactive chest execution, which are separate owners rather than invented inputs.

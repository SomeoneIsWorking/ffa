---
id: 99
title: Native item state had no reachable effect boundary
status: resolved
symptom: The native session could hold decoded FFA item records but pressing a physical control could not consume an item or change player state
tags: native-game,inventory,item-use,ffa
created: 2026-08-29
updated: 2026-08-29
state-items: S007,S010,S016
---

Root cause: the inventory port stopped at storage. It also keyed item definitions as if they began
at one, although FFA's unified menu IDs reserve `$01..$08` for spells and begin item IDs at `$09`.
No native effect owner or MP state existed at the session boundary.

Resolution: item definitions now retain FFA's unified IDs; `item_effects.gd` ports the decoded
Cure-family HP/MP field mapping, `player_mana.gd` owns bounded MP recovery, and the native session
uses the C key as an adapted quick-item action. The explicit fixture seeds unified item `$09`, so a
real session input consumes one multi-use charge and restores HP through the production vitals
owner. Status-clearing items and the bounded hit/timer status lifecycle are now separate resolved
boundaries; status presentation, other spell/menu effects, and persistence remain explicit gaps.

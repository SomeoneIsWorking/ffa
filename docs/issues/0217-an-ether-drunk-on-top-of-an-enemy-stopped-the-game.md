---
id: 217
title: An Ether drunk on top of an enemy stopped the game
status: fixed
symptom: Using an Ether with a knight on the very spot of the hero ended in "attack frame $48 does not exist".
tags: love,combat,items,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

What heals or refreshes shows a sparkle that is an attack object of a spell's class with range 0. An enemy on the very same pixel was
struck by it; the impact asks for the frame `$10` on, and the sparkle's last frame `$38` has none. FFA has the same hole
(`playerOrFriendlyAttackCollisionHandling` 01:5CE4) and reads whatever lies there.

## Fix

An attack object of a spell's class strikes only with a spell that attacks behind it (`AttackRuntime:_strike`).

## Test

`love/app/player_attack_selftest.lua` puts that sparkle on top of an enemy. Found by the scripted player (plan 0192).

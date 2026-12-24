---
id: 224
title: A hero thrown against the edge of a tree could never move again
status: fixed
symptom: In the fir wood at 00(6,12) a blow threw the hero west along a tree; from then on no direction moved them.
tags: love,world,player,S005
created: 2026-12-24
updated: 2026-12-24
state-items: S005
---

## Cause

When the throw ends the hero is set onto the 8 px grid (`Simulation:snap_to_grid`). The nearest point was the line between the way and the
tree, which belongs to the tree's cell. That cell has a height (0) but no ground, so the hero stood one level over the wood's floor (-1), and
every step from there was too high.

## Fix

The grid point must be ground; else the ground beside it is taken, as at a shore a boat lands on.

## Test

`love/app/player_contact_selftest.lua`, `assert_beside_a_tree`. Found by the scripted player (plan 0192).

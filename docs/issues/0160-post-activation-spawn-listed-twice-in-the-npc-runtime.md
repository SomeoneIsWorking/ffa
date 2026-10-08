---
id: 160
title: A spawn after activation is listed twice in the NPC runtime
status: resolved
symptom: A room-story spawn_npc in a live area raises "source object $NN appears more than once in collision candidates" from the shield-contact pass in App:update.
tags: love,room,npc,story
created: 2026-10-08
updated: 2026-10-08
state-items:
---

## Cause

`App:activate_room` hands `current.actors`, which is `Lifecycle.entries`, to the NPC runtime as its
target list, so both owners hold one table. `Lifecycle:add_source_actor` appended the new entry, then
the story bootstrap's `NpcRuntime:add_target` appended it again: the target was listed twice, ticked
twice for damage recovery, and the actor list fell out of index alignment.

## Fix

`NpcRuntime:add_target` became `NpcRuntime:attach_actor`: the lifecycle appends, the runtime only builds
the actor, and refuses unless the target is the list's newest entry with no actor yet.

## Evidence

Reproduced in a New Game session at (7,5) by running the story-spawn sequence (`add_source_actor`
then `add_target`) by hand: the entry appeared twice, 4 targets against 3 actors. `love/app/passive_respawn_selftest.lua` asserts one entry and
one actor per target after a respawn through the same seam; with the old append restored it fails
with the collision-candidates assertion above.

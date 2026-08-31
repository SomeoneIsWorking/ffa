---
id: 134
title: Native Dark status does not affect the authored world
status: resolved
symptom: Dark now remaps the player sprite, but the authored 3D world retains its normal background, ambient light, and sun throughout the status.
tags: godot,world,status,dark,presentation,S016
created: 2026-08-31
updated: 2026-08-31
state-items: S016
---

Root cause: the source effect has two distinct presentation outputs—OBP1 `$bf` for the player and
BGP `$3f` for the background—but the native status presentation boundary owned only the player
billboard. The authored world had no adapter consuming the authoritative Dark bit, and applying its
policy inside the already-ratcheted session would mix visual rules into orchestration.

### Resolution (2026-08-31)

`dark_world_presentation.gd` now owns the authored-world response and is composed as the scene's
`WorldEnvironment`. Since authored 3D colours have no Game Boy palette indices, it does not claim a
literal BGP remap: BGP `$3f` makes three of four source indices darkest, so the adapter retains the
evidenced one-in-four fraction across background colour, ambient energy, and direct-light energy.
Repeated presentation is idempotent, and clearing Dark restores the scene-authored values. The
real production scene proves both states alongside the independent player OBP1 transition.

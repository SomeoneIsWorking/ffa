---
id: 108
title: NPC collision preflight mixed authored-map and room-local coordinates
status: resolved
symptom: Live $90/$b0 phase-zero preflights treated authored positions near x=95 as a 20x16 FFA collision field and returned playfield_boundary
tags: godot,npc,collision,coordinates,ffa
created: 2026-08-30
updated: 2026-08-30
state-items: S010,S016
---

Root cause: `npc_collision_adapter.gd` derived FFA nearest-tile coordinates directly from global
authored `Vector3` positions, then passed the resulting room-local metatile positions to the global
floor query.

Resolution: the high-action boundary receives explicit room-local source bytes, derives the actor's
authored-room origin independently, and translates both occupancy probes back into that room. The
roster always converts authoritative gameplay position; the actor applies private modulo-256
presentation toggles afterward, so a visual room crossing cannot corrupt the bytes. Focused
mutation-sensitive translation checks and the real-ROM Jellyfish/Swampman session cover both sides.

---
id: 90
title: Native combat collision is not wired into the session
status: partial
symptom: Native attack resolver exists but no attack input or damage state changes in the native session
tags: native-game,combat,damage,session
created: 2026-08-28
updated: 2026-08-28
---

Root cause: the native session now owns movement, the Godot session runs the sword timeline, and both native resolvers can identify a first eligible target, but the ROM damage path still needs session-owned AP/elements/charge/RNG inputs and deferred application. The Godot scene uses one hand-authored Rabite fixture and reports a collision without mutating HP. The attack-frame contract is decoded from bank01:$5b6d and attackSwordFrame1 at bank01:$60ff: speed is header byte +0, collision flags +1, metasprite row +2, attack object ID +3, range +4, followed by the graphics/mapping pointers and 16 directional streams. The sword values are speed 4, collision $48, object ID $05, and range $0a. The bounded `weapon_damage_resolver.gd` now reproduces the evidenced physical-defense, weakness/immunity, charge, and injected-random queue arithmetic; `target_state.gd` and `player_vitals.gd` own saturating deferred/current HP transitions. Next step: compose those owners with explicit FFA attack inputs and a session-level deferred-application regression before claiming playable combat.

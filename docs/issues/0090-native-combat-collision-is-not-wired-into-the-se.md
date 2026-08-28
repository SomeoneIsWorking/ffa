---
id: 90
title: Native combat collision is not wired into the session
status: partial
symptom: Native combat has one authored Rabite but does not yet compose the full NPC collision and action system
tags: native-game,combat,damage,session
created: 2026-08-28
updated: 2026-08-28
---

Root cause: the native session initially had only the sword timeline and collision resolver; the ROM damage path needed session-owned AP/elements/charge/RNG inputs and deferred application. The Godot scene now loads an explicit native development fixture, decodes FFA equipment and Rabite stats during initialization, consumes Will charge, advances the FFA random table, queues the evidenced physical damage scalar with processHitNpc's high-bit marker, and applies it when the ported npcRunBehavior timer expires. It also ports the player-side eight-pixel planar contact check, player total DP input, `playerHit` arithmetic, the `$3c` damaged timer, and the zero-HP defeat boundary. `npc_action_dispatcher.gd` now ports directly evidenced turn, reverse, step, speed, face, and walk-in-place action entries and explicitly refuses the opaque object-jump wrappers, but the dispatcher is not yet composed into a moving actor. It still uses one hand-authored Rabite fixture, and broader NPC behavior is not yet composed with the session. The attack-frame contract is decoded from bank01:$5b6d and attackSwordFrame1 at bank01:$60ff: speed is header byte +0, collision flags +1, metasprite row +2, attack object ID +3, range +4, followed by the graphics/mapping pointers and 16 directional streams. The sword values are speed 4, collision $48, object ID $05, and range $0a. The bounded `weapon_damage_resolver.gd` reproduces the evidenced physical-defense, weakness/immunity, charge, and injected-random queue arithmetic; `enemy_contact_damage.gd` owns the contact predicate and enemy-to-player formula; `target_state.gd` and `player_vitals.gd` own saturating deferred/current HP transitions. Next step: compose the full NPC behavior/action boundary and replace the one-target fixture with authored actor instances before claiming complete playable combat.

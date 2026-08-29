---
id: 90
title: Native NPC behavior stops at unsupported action boundary
status: partial
symptom: Native combat has a data-driven authored Rabite roster whose direct and both object-jump action paths are composed, but other NPC action families still stop the actor
tags: native-game,combat,damage,session
created: 2026-08-28
updated: 2026-08-29
---

Current state: `godot/game/npc_action_dispatcher.gd` now ports action `$02` as a source-backed projectile request and completes the disassembly's sparse no-op action entries
(`$00`, `$16-$1a`, `$40-$43`, `$60-$63`, `$80-$8f`, `$a0-$af`, and `$c0-$c3`), while keeping the live `$90-$9f`, `$b0-$bf`, and `$c4-$df` families as explicit
unported boundaries. `godot/game/npc_object_jump.gd` ports the `$20-$3f` and `$44-$5f` action-table wrappers reached
through `call_03_5535`, which load underlying `$00-$1f` and `$24-$3f` profiles for `call_01_7647`, while
`godot/game/npc_object_jump_handler.gd` ports the `$64-$7f` `objectJumpHandler` wrappers, which
load underlying `$44-$5f` profiles and select the matching secondary arc table. Rabite `$6c-$7b`
therefore uses the handler path. Both preserve signed Y/X movement, all four FFA direction
transforms, blocked authored-floor queries, and terminal `$80` profile completion.
Other NPC action families and full actor parity remain open. The `$c4-$df` family has not been
guessed into a profile-only movement port: its `$5499` preflight depends on collision flags,
nearest 8x8 metatile coordinates, and `checkObjectTileCollisions` before `$a4-$bf` movement.
`godot/game/npc_collision_adapter.gd` now owns and integrates that first preflight half: it uses
the exact signed `data_01_772f` offsets, FFA direction transforms, collision-field bounds, mode
gates, and two adjacent authored-floor occupancy queries. Because the authored world has no ROM
metatile-attribute table, the occupancy query is an explicit native semantic projection, not a
claim of byte-identical `getRoomMetaTileAttributes` behavior. The `$7647` movement continuation
and its profile termination remain unresolved, so the actor records the preflight evidence and
stops at the existing opaque-action boundary. The native action owner also ports
action `$1b`'s zero-movement `processPhysicsForObject` call and behavior-delay write to `1`. The
Rabite projectile request now resolves through `ffa_projectile_decoder.gd`, `npc_projectile.gd`, and
`native_npc_projectile_roster.gd`; the native type-$00 `$62` cardinal path preserves the three FFA
projectile slots, decoded eight-pixel movement/size/power, authored-floor blocking, and playerHit
damage. Non-cardinal projectile classes and status-effect delivery remain unported. The
player attack owner now selects
the four normal or four special directional streams from the exact Will-bar-full branch and the
held-direction level; spell/item effects and the special-attack timer remain unported.

Root cause: the native session initially had only the sword timeline and collision resolver; the ROM damage path needed session-owned AP/elements/charge/RNG inputs and deferred application. The Godot scene now loads an explicit native development fixture, decodes FFA equipment and Rabite stats during initialization, consumes Will charge, advances the FFA random table, queues the evidenced physical damage scalar with processHitNpc's high-bit marker, and applies it when the ported npcRunBehavior timer expires. It also ports the player-side eight-pixel planar contact check, player total DP input, playerHit arithmetic, the $3c damaged timer, and the zero-HP defeat boundary. npc_action_dispatcher.gd owns the directly evidenced turn, reverse, step, speed, face, no-op, and speed-scaled timed walk-in-place action entries; npc_object_jump.gd owns the `$20-$3f` and `$44-$5f` call_03_5535 wrappers and their `$00-$1f`, `$24-$3f` call_01_7647 profiles; npc_object_jump_handler.gd owns the `$64-$7f` objectJumpHandler wrappers and their `$44-$5f` base profiles plus secondary tables; npc_collision_adapter.gd owns the bounded `$5499` preflight for `$c4-$df`; native_npc_actor.gd composes these with the corrected behavior delay, authored source-pixel selector inputs, target state, shared RNG, and authored floor query; native_npc_roster.gd binds three stable, hand-authored Rabite instances and their billboard markers without moving simulation into the session. The native sword path now selects FFA's normal versus full-Will special family, then holding versus standing directional stream from the input level. Broader NPC action families, spell/item effects, props, room streaming, saves, menus, and parity coverage remain incomplete. The attack-frame contract is decoded from bank01:$5b6d and attackSwordFrame1 at bank01:$60ff: speed is header byte +0, collision flags +1, metasprite row +2, attack object ID +3, range +4, followed by the graphics/mapping pointers and 16 directional streams. The sword values are speed 4, collision $48, object ID $05, and range $0a. The bounded weapon_damage_resolver.gd reproduces the evidenced physical-defense, weakness/immunity, charge, and injected-random queue arithmetic; enemy_contact_damage.gd owns the contact predicate and enemy-to-player formula; target_state.gd and player_vitals.gd own saturating deferred/current HP transitions. Next step: resolve the `$7647` continuation and then port the remaining NPC action families before claiming complete playable combat.

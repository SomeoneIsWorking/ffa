---
id: 92
title: Native Rabite projectile path is bounded to FFA type zero
status: partial
symptom: The native Godot session previously stopped at NPC action $02 instead of adapting the FFA projectile spawn and movement path
tags: native-game,combat,projectile,assets
created: 2026-08-29
updated: 2026-08-29
---

`bank03:$4ec9` calls `npcSpawnProjectile`; `bank00:$2782` selects the projectile type from NPC
stats byte `+9`, and the real Rabite row selects type `$00`. `bank09:$4479` type `$00` is a
`$62` enemy-cardinal projectile with speed `$08`, size `$08`, element `$01`, power `$0a`, status
`$00`, and simple pattern bytes `$11,$08,$00,$00`. `ffa_projectile_decoder.gd` decodes those
fields and the bounded eight-tile 2bpp presentation during native initialization; the ROM is then
released and no native tick reads it.

`npc_action_dispatcher.gd` emits a typed spawn request for action `$02`. The app-owned
`native_npc_projectile_roster.gd` preserves FFA's three runtime slots, while `npc_projectile.gd`
ports the initial delay, decoded speed cadence, cardinal direction rotation, 8-pixel movement, and
inclusive size-range player collision on the common 1/16 voxel lattice. `enemy_projectile_damage.gd`
applies the source elemental-resistance reduction and delegates the shared `playerHit` arithmetic
to `player_hit_damage.gd`.

The self-test uses a synthetic bounded table plus the supplied validated ROM. The real session test
forces action `$02` at an authored position, proves the projectile marker is created and consumed on
the player, and verifies native HP/timer state. Remaining gap: other projectile types and `$72`,
`$3a`, melee, pattern, status-effect, and shield-collision families require their own source-backed
owners; no unsupported class is silently treated as type `$00`.

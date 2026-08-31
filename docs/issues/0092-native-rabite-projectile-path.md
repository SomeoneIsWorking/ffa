---
id: 92
title: Native projectile paths are source-family bounded
status: partial
symptom: The native Godot session previously stopped at NPC action $02 instead of adapting the FFA projectile spawn and movement path
tags: native-game,combat,projectile,assets
created: 2026-08-29
updated: 2026-08-31
---

`bank03:$4ec9` calls `npcSpawnProjectile`; `bank00:$2782` selects the projectile type from NPC
stats byte `+9`. `bank09:$4479` type `$00` is a
`$62` enemy-cardinal projectile with speed `$08`, size `$08`, element `$01`, power `$0a`, status
`$00`, and simple pattern bytes `$11,$08,$00,$00`. `ffa_projectile_decoder.gd` now decodes all 40
bounded rows and their 2bpp presentation during native initialization; the ROM is then released and
no native tick reads it. Eleven rows (`$00`, `$02`, `$03`, `$05`, `$09`, `$0d`, `$0e`, `$0f`, `$1f`,
`$23`, `$24`) share the source `$62` cardinal movement family; the remaining enemy-ranged rows with
collision flags `$72` use the separate source aim-and-steer path.

`npc_action_dispatcher.gd` emits a typed spawn request for action `$02`. The app-owned
`native_npc_projectile_roster.gd` preserves FFA's three runtime slots and selects the decoded
definition by each spawn request, while `npc_projectile.gd` ports the initial delay, decoded speed
cadence, cardinal direction rotation, aimed `$72` vector initialization, eight-step free-direction
steering, and the `$60` owner-relative melee pattern on the common 1/16 voxel lattice. The roster
resolves the melee projectile's live NPC owner each tick, so an attack follows the actor rather than
copying a stale spawn position.
`enemy_projectile_damage.gd`
applies the source elemental-resistance reduction and delegates the shared `playerHit` arithmetic
to `player_hit_damage.gd`.

The self-test uses a synthetic bounded table plus the supplied validated ROM. The real session test
forces action `$02` at an authored position, proves the projectile marker is created and consumed on
the player, and verifies native HP/timer state; it also exercises a four-tile `$72` definition and
the decoded three-record `$60` melee pattern. Remaining gap: `$3a`, friendly melee `$38`,
status-effect, and shield-collision families require their own source-backed owners; no unsupported
class is silently treated as a `$62` cardinal, `$72` free-direction, or `$60` melee projectile.

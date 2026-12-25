---
id: 92
title: Native projectile paths are source-family bounded
status: fixed
symptom: The native session stopped at NPC action $02 instead of adapting the FFA projectile spawn and movement path
tags: native-game,combat,projectile,assets
created: 2026-08-29
updated: 2026-09-30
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
definition by each spawn request, while `love/game/npc_projectile.lua` ports the initial delay, decoded speed
cadence, cardinal direction rotation, aimed `$72` vector initialization, eight-step free-direction
steering, and the `$60` owner-relative melee pattern on the common 1/16 voxel lattice. The roster
resolves the melee projectile's live NPC owner each tick, so an attack follows the actor rather than
copying a stale spawn position.
`love/game/projectile_damage.lua`
applies the source elemental-resistance reduction and delegates the shared `playerHit` arithmetic
to `love/game/player_hit_damage.lua`.

The self-test uses a synthetic bounded table plus the supplied validated ROM. The real session test
forces action `$02` at an authored position, proves the projectile marker is created and consumed on
the player, and verifies native HP/timer state; it also exercises a four-tile `$72` definition and
the decoded three-record `$60` melee pattern. Remaining gap: `$3a`, friendly melee `$38`,
status-effect, and shield-collision families require their own source-backed owners; no unsupported
class is silently treated as a `$62` cardinal, `$72` free-direction, or `$60` melee projectile.

## LÖVE product status (2026-09-30)

`love/game/npc_projectile.lua`, `projectile_runtime.lua`, `projectile_damage.lua` and `player_hit_damage.lua` own the `$60`/`$62`/`$72` families; the remaining source families are still unported.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Closed (2026-12-26)

Settled in LÖVE: `love/assets/projectile.lua` decodes the rows and `love/game/projectile_runtime.lua` flies them, for enemies and bosses
(the story is played through with them; not every row was tried by itself). The files named above are
of the Godot version, which is gone.

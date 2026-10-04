---
id: 90
title: Native NPC behavior stops at unsupported action boundary
status: resolved
symptom: Real-ROM NPC behavior-table actions could reach unsupported native actor families and stop simulation
tags: native-game,combat,damage,session
created: 2026-08-28
updated: 2026-10-04
state-items: S010,S016
---

Root cause: the native action router was implemented family by family and had no owners for bank03's
`$52a4/$52f8` cadenced-motion and `$53b7` melee-motion state machines. Those are not independent
movement profiles: both call the shared `$5499` collision preflight and then reuse `$50-$5f`
`call_01_7647` profiles through wrapper arguments derived from the public action. Treating them as
generic direct actions or duplicating their profiles would lose their private timing state and create
a second movement-profile authority.

Resolution: `love/game/npc_cadenced_motion.lua` now owns `$90-$9f`, including the exact 68-byte
delay stream, runtime `+7` repeat counter, behavior delays 1/4, phase-zero preflight, profile alias,
and modulo-256 coordinate toggles. `love/game/npc_melee_motion.lua` owns `$b0-$bf`, including the
exact 35-byte phase stream, runtime `+3` pending pose selector, six-byte NPC_DATA pose lookup,
phase-zero preflight, profile alias, and coordinate toggles at returned phases 9 and 27.
`love/game/npc_object_jump.lua` remains the single profile implementation, `love/game/npc_collision_adapter.lua` owns the
shared `$5499` preflight, and `love/game/npc_actor.lua` composes collision-low-nibble clear/restore plus
local-coordinate presentation without moving authored gameplay geometry.

Evidence: the byte-identical ROM build anchors all addresses and tables. The real-ROM asset self-test
audits all 960 behavior-table action bytes and all 191 NPC_DATA rows: the table contains 32
`$90-$9f` and 36 `$b0-$bf` references, while 24 and 17 NPC selectors respectively can reach those
families. `love/selftest.lua` exhausts every legal aliased profile phase, both timing
tables, blocked phase-zero behavior, counters, collision restoration, pending-pose consumption, and
coordinate projection; 565 checks pass, and the complete LÖVE project check passes.

The unsupported-action symptom is resolved. The authored roster now includes source-backed
Jellyfish and Swampman representatives whose real selectors enter both high families. A later
mutation-tested live oracle compared all 60 public high actions in four directions under both forced
collision verdicts: 480/480 cases and 36,992/36,992 ticks are exact, including runtime `+6`.
Organic selection/spawn, natural collision projection, object-to-object effects, applied billboard
pose, and whole-session timing remain S016/RE-frontier gaps rather than reasons to reopen this issue.

## LÖVE product status (2026-09-30)

`love/game/npc_cadenced_motion.lua` and `love/game/npc_melee_motion.lua` own both families and `love/selftest.lua` exercises them, but the live per-action differential cannot run: issue 0145.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — the boundary was not where the issue said it was

**`npcActionJumptable` at bank03 `$4c55-$4e54` has 256 entries** (one little-endian handler address per
action byte) with **201 distinct targets**, decomposed by the new owner into **24 named families over
`$00-$df`** plus an `undefined_dispatch_row` family for `$e0-$ff` (`$4e15-$4e54`, none of whose targets is
a bank03 handler). The census is asserted, so it cannot drift.

**The boundary is not in the behaviour path.** `npcBehaviorTable $563e` is 30 rows × 32 = 960 action
bytes using 85 distinct actions, and **every one of the 960 dispatches successfully**. The action
boundary is `$01`, `$03` and `$e0-$ff` — none of which the behaviour table can select.

Refusals are by family and address: `$01` → `npcDeathAction`, bank03 `$4e7c`, reached from `damageNpc`'s
killed path; `$03` → `call_03_4ef0`, bank03 `$4ef0`; `$e0-$ff` → the undefined table rows.

**Why it was not extended past `$03`, which is the honest part.** `$4ef0` is one
`processPhysicsForObject` tick per behaviour tick with a `C-1` phase, and `npcSpawnProjectileAction`
(`$4eec`) falls into it after spawning — so `$02` (45 behaviour-table references) is *also* wrong today:
it completes immediately and never steps. But `$4ef0`'s movement is the full `processPhysicsForObject`
per-direction collision path (`$0709-$07ab`: `getObjectPositionAndCollisionInfo`,
`checkObjectTileCollisions`, `ifPlayerThen_A_Equal_B_Minus_1_And_F0`,
`checkPlayfieldBoundaryCollision`, `moveObject`), which `npc_motion.lua` models only for the *other* step
path (`$55fb`). Worse, `B` is `NPC_DATA+$0e` on the `$02→$03` entry but
`NPC_DATA[$0a + checkStepAnimation]` on a fresh selection, and LÖVE carries one constant `object_speed`.
The guest producer cannot force `$03`, so porting it would be a fake mechanism. **Open question for the
RE frontier, recorded not guessed:** does `processPhysicsForObject` need a second model in
`npc_motion.lua`, or should `object_speed` become the per-tick `NPC_DATA[$0a + step]` byte? The same gap
affects `$06-$0d` (turns), `$10-$15` (`processDelay`) and `$1b` — all move the guest and do not move here.

The one behavioural change made: `ld_C_into_A` (`$4eb3` is literally `ld A,C; ret`) returned
`action_result = 0, complete = true` unconditionally; it now returns the action phase untouched.

**One gap in the new selftest, stated rather than papered over:** removing `undefined_dispatch_row` from
`families_for` is not caught, because no source NPC reaches one — that report is empty by construction.

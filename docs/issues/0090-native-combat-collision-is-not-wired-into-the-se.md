---
id: 90
title: Native NPC behavior stops at unsupported action boundary
status: open
symptom: Real-ROM NPC behavior-table actions could reach unsupported native actor families and stop simulation
tags: native-game,combat,damage,session
created: 2026-08-28
updated: 2026-09-30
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

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

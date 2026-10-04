---
id: 142
title: Ordinary attack collision strands player dispatch
status: resolved
symptom: A collision-refused ordinary sword launch leaves player attack state 2, preventing subsequent attack edges; an entered attack state with empty slots is never scheduled.
tags: love,combat,dispatch,S016
created: 2026-09-05
updated: 2026-09-30
---

## Root cause

The session used object/special presence as its only continuation scheduler and only published
completion after a continuing tick. Ordinary placement can retire the first record, leaving neither
a live slot nor a scheduled completion while the player stays in attack state2. Source launch
`01:4a60–4a68` instead restores state0 immediately when equipped dispatch returns Z. Continuing
`gameStateAttack` calls the real dispatcher even with no slots, then restores state0 at `01:4ede`.

## Resolution

`FfaNativePlayerAttackRuntime.start` reports whether the launch has surviving work. The existing
`FfaNativeAttackStep.publish` handles launch and continuation completion without ticking the launch
twice. `needs_advance` includes entered player attack state independently of object lifetime; an
empty runtime tick reports completion, matching the original dispatcher's zero-survivor return.
The real session regression failed 13/25 checks before the change and passes 25/25 afterward;
the focused publisher fixture passes 104 checks. The differential's 20 real-guest lifecycle cases distinguish
accepted/refused launches, entered empty dispatch, timer waiting, and final-record retirement in all
four directions. Its comparator rejects state, slot, timer, record-step and call-count mutations.

## LÖVE product status (2026-09-30)

`love/game/attack_runtime.lua` has no equivalent launch/continuation publication proof and the attack object state machine is missing: issue 0153.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.


## Resolution (2026-10-04) — the strand is the zero-survivor pass, not the scheduler

The session used object/special presence as its only continuation scheduler and published completion only
after a continuing tick, so ordinary placement could retire the first record and leave neither a live slot
nor a scheduled completion while the player stayed in attack state 2. The guest does neither: the source
launch at `01:4a60-4a68` **restores state 0 immediately when the equipped dispatch returns Z**, and
continuing `gameStateAttack` **calls the real dispatcher even with no slots**, restoring state 0 at
`01:4ede`.

Ported into `love/game/attack.lua`:

- `Attack:enter_attack_state` writes `$02` *before* the dispatch (`01:4a57-4a59`); previously the `$02`
  write was implicit in `route_input`.
- `Attack:finish_dispatch` is the single zero-survivor restore, with the `$4a60` re-read guard
  (`if self.state ~= ATTACK then return`).
- `Attack:launch_dispatch` composes enter → dispatch → settle, so a refused launch is back to `$00`
  within the launch frame.
- `Attack:advance_attack_state` gates on `$02` (`$4eb1/$4eb3`), so a non-attack state returns without
  running the pass; `AttackRuntime:dispatch_pass` walks all seven entries unconditionally
  (`$52bc-5bd` skips a `$00` byte, `$52c9` returns Z iff C == 0) and exposes `{ok, ran, survivors}`.
- The restore fires on **any** zero-survivor pass, including an empty table (`$4edc-4ede`).

**A second strand, found while porting:** `begin` returned `slot.active` instead of the launched slot's C
(`$5b30-5b42` is that slot's `inc C`), and `begin` did `self.slots = {}` — retiring live slots the guest
never touches. `$5b33-5b37` writes one byte; `$5d82 playerAttackDestroy` is a separate routine the launch
never calls. Both corrected.

`love/game/attack_dispatch_lifecycle_selftest.lua` covers it: an ordinary placement that retires the first
record still publishes completion, a zero-survivor continuation calls the dispatcher, and the state-0
restore happens at the guest's frame. `check_player_attack_oracle.py` is unchanged at **355/355 cases and
4367/4367 ticks** with 35 mutations rejected, and `check_npc_damage_recovery_oracle.py` at **1,241/1,241**.

`love/app.lua`'s gate now calls `advance_attack_state`, so the session gates on `$02` and reads
`survivors`. Note the continuation sits **outside** the `can_combat() and not effect_requested` guard: the
guest's `gameStateAttack` runs every frame while state is `$02`, so gating it on the combat flag would drop
the pass whenever an item or spell was used that frame.

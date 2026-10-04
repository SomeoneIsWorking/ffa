---
id: 109
title: No deterministic live NPC action oracle
status: resolved
symptom: NPC actions $90-$9f, $b0-$bf, and $c4-$df have source-derived tests but no action-by-action comparison against the running byte-identical guest
tags: love,npc,oracle,harness,re
created: 2026-08-30
updated: 2026-10-04
---

State: S016. The source-derived native implementations had no deterministic guest checkpoint/forcing seam that could replay identical action cases and stop at the first semantic divergence. Root cause: the emulator boundary exposed disk save states and read-only watches, but no transactional in-memory checkpoint/CPU-step-bounded invocation contract or cohesive forced-action fixture/trace owner. Success requires mutation-sensitive comparison of the shipping actor behavior against live guest state without growing src/main.cpp or duplicating action semantics.

### Resolution (2026-08-30)
Root cause fixed: Machine now owns same-ROM opaque logical checkpoints, transactional core restore, and guarded CPU-step-bounded guest invocation; hooks/probe/app/Python/native owners provide an isolated live action differential without growing main.cpp. The oracle compared 480/480 cases and 36,992/36,992 ticks exactly (all 60 actions, four directions, allowed/blocked), and rejected an injected phase mutation. It exposed and fixed discarded cadenced/melee positions, incomplete zero-delay recursion, and missing outer terminal delay 1. Limits remain explicit: forced records/verdict, no organic selector/spawn, natural collision projection, object collision, applied billboard pose, or frame/cycle timing.

## LÖVE product status (2026-09-30)

The live NPC action oracle cannot run against LÖVE: issue 0145.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04) — the stale note; the leg runs

**This issue's "LÖVE product status: cannot run against LÖVE: issue 0145" is superseded.** 0145 is resolved
and `tools/check_npc_action_oracle.py` **does** run the LÖVE leg against the same guest producer: **exit 0
at 528/528 cases and 37,760/37,760 ticks exact** (allowed 264/264, blocked 264/264), with the denominator
unchanged (`EXPECTED_CASES` 528, `EXPECTED_ACTIONS` 60, `COMPARED_FIELDS` 4, `STATE_FIELDS` 12 plus
`object_direction`) and mutations grown 5 → 11, one per compared family, all rejected.

What is **genuinely still missing**, and deliberately not papered over: the corpus is **forced-action
only**. `EXPECTED_ACTIONS` is fixed by the reserved `src/app/npc_action_oracle_main.cpp` and
`src/hooks/npc_action_fixture.cpp`, so there is still no organic selector/spawn case, no whole-session
timing, no organic collision projection, and no case for `$02`/`$03`. Growing the corpus needs the guest
producer, which is reserved.

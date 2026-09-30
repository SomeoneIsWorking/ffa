---
id: 109
title: No deterministic live NPC action oracle
status: open
symptom: NPC actions $90-$9f, $b0-$bf, and $c4-$df have source-derived tests but no action-by-action comparison against the running byte-identical guest
tags: love,npc,oracle,harness,re
created: 2026-08-30
updated: 2026-09-30
---

State: S016. The source-derived native implementations had no deterministic guest checkpoint/forcing seam that could replay identical action cases and stop at the first semantic divergence. Root cause: the emulator boundary exposed disk save states and read-only watches, but no transactional in-memory checkpoint/CPU-step-bounded invocation contract or cohesive forced-action fixture/trace owner. Success requires mutation-sensitive comparison of the shipping actor behavior against live guest state without growing src/main.cpp or duplicating action semantics.

### Resolution (2026-08-30)
Root cause fixed: Machine now owns same-ROM opaque logical checkpoints, transactional core restore, and guarded CPU-step-bounded guest invocation; hooks/probe/app/Python/native owners provide an isolated live action differential without growing main.cpp. The oracle compared 480/480 cases and 36,992/36,992 ticks exactly (all 60 actions, four directions, allowed/blocked), and rejected an injected phase mutation. It exposed and fixed discarded cadenced/melee positions, incomplete zero-delay recursion, and missing outer terminal delay 1. Limits remain explicit: forced records/verdict, no organic selector/spawn, natural collision projection, object collision, applied billboard pose, or frame/cycle timing.

## LÖVE product status (2026-09-30)

The live NPC action oracle cannot run against LÖVE: issue 0145.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

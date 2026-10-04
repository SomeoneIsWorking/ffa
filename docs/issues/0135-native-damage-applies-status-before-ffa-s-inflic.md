---
id: 135
title: Native damage applies status before FFA's infliction window
status: resolved
symptom: A successful native status roll mutates player flags, timers, Moogle defense, and presentation immediately instead of opening FFA dialog 20 and applying the status only after its labels are dismissed
tags: love,status,window,timing,combat,S016
created: 2026-08-31
updated: 2026-10-04
state-items: S016
---

State: S016. Root cause: the production damage boundary called the immediate status helper, so it combined RNG resolution with durable mutation and had no owner for giveStatusEffect's deferred dialog transaction.

### Resolution (2026-08-31)
Split post-hit RNG from application, added a source-derived status-window state owner plus
drawing/controller peers, and made the session pause all gameplay while the transaction opens,
scans Moogle-to-Poison labels, requires fresh dismissal input, closes, then applies the status,
refreshes derived combat state, and records exact SFX/music request IDs. Focused pure and real-ROM
production tests cover exact timing, held-input isolation, multiple labels, deferred Moogle DP, and
lethal-hit completion. The controller now also follows `setTemporaryMusic` for every lower status:
Moogle selects `$12`, the others select `$1e`, and the persistent selection returns only after the
final lower status clears.

## LÖVE product status (2026-09-30)

`love/game/status_infliction.lua` owns the deferred window and records SFX/music requests, but nothing plays them and no LÖVE test pins the full label cadence: issues 0151 and 0152.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

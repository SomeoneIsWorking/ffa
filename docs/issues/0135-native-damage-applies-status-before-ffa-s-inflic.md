---
id: 135
title: Native damage applies status before FFA's infliction window
status: resolved
symptom: A successful native status roll mutates player flags, timers, Moogle defense, and presentation immediately instead of opening FFA dialog 20 and applying the status only after its labels are dismissed
tags: godot,status,window,timing,combat,S016
created: 2026-08-31
updated: 2026-08-31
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

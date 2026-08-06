---
id: 15
title: Input logs are only replayable if the session began from the same initial state
status: open
symptom: A session recorded in a house replays to the title screen instead; check-extract reported map $07 room (1,1) with 27 differing clusters
tags: testing,fixtures,design-flaw
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** run.sh loads scratch/saves/ffa.sav when it exists, so a session recorded after a save was in place starts from a DIFFERENT machine state than a cold-boot replay. The button timings are then meaningless — the replay diverges immediately and silently, landing somewhere plausible.

**Immediate consequence:** the house session could not be committed as a fixture. The two fixtures that DO work (ingame.log, enemies.log) were both recorded from a cold boot with no save present.

**Fix needed (not yet done):** the input log must record its starting condition — no save / battery sha1 / save-state sha1 — and replay must refuse when it does not match, instead of replaying into a different game. Until then, only record fixtures with `./run.sh --fresh` and no .sav present.

**Not lost:** the house SAVE STATE still proved template decoding wrong (1/80), which is what mattered.

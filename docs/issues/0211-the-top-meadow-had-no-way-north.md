---
id: 211
title: The top meadow had no way north
status: resolved
symptom: From the vine's top at $00 (3,2) nobody could go on to the pass and the far side of the desert's cave.
tags: love,map,S007
created: 2026-12-24
updated: 2026-12-24
state-items: S007
---

Found by the story player. FFA's way off the ledge runs through the small wood west of the meadow, which the hand-designed map gives
up for the croft below. The dark firs across the meadow leave stumps when cut, so the wood was the only way.

The row of dark firs now has a gap at (33, 19), with a fir that the axe fells behind it. The gap is a new stage record, `clearing`:
that picture cell is drawn and walked as another of FFA's tiles (`data/diorama/stages/README.md`). `love/app/stage_story_selftest.lua`
walks from the vine's top to the pass once that fir is cut.

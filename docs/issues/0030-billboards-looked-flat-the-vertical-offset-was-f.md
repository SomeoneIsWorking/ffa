---
id: 30
title: Billboards looked flat; the vertical offset was fine all along
status: resolved
symptom: Sprites in the diorama appeared to lie flat on the floor rather than stand upright
tags: render,method
created: 2026-08-06
updated: 2026-08-06
---

They were upright the whole time. I first blamed the camera-right vector, derived from view_proj rows, and replaced it with one computed from eye/target — the render came out BYTE-IDENTICAL, because the derived vector had already normalised to (1,0,0).

What settled it was a diagnostic rather than another guess: multiply the billboard height by 4 and measure the rendered sprite. Extent went to 133 px, i.e. ~33 px at 1x, which is what a 16 px sprite should occupy when a 16 px metatile spans ~56 px. The billboard was correct; a small, largely transparent sprite simply does not look tall.

Lesson: an identical render after a "fix" is information — it says the thing changed was not the cause. Measure the quantity in question instead of adjusting the next plausible suspect.

(The eye/target derivation was kept anyway: it is clearer and stays correct if the camera ever orbits.)

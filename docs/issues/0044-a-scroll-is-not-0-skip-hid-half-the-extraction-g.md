---
id: 44
title: A 'scroll is not 0' skip hid half the extraction gate's denominator for the whole project
status: resolved
symptom: check-extract.sh printed 'pixel check: SKIPPED — scroll is (160, 0)' on the enemies fixture, so the rasteriser's denominator was ONE room on ONE map. The frontier recorded the fix as needing a new base-ROM input log parked at scroll 0; three attempts to produce one failed and the item sat open.
tags: extract,render,gotcha,instruments
created: 2026-08-12
updated: 2026-08-12
---

## Cause

Not a missing fixture. A wrong belief, stated in a comment and then trusted for months:

    Requires the room to be at scroll 0, otherwise the screen is a window into a
    scrolled tilemap and the comparison is meaningless.

The BG map is 32x32 tiles and WRAPS; a room is 20x16. The game writes a room somewhere in that map
and sets SCX/SCY so the room's top-left lands at screen (0,0). **SCX records where the room sits in
the tilemap, not where it sits on screen.** A settled room is always displayed from the screen
origin, so the naive comparison was correct all along and the skip was throwing away a passing test.

`src/main.cpp:910` had already worked this out for the DIORAMA — 'THE SCROLL IS AN OFFSET, NOT A
REASON TO GIVE UP', with a note that the two authored maps were exactly the two that happen to sit
at the origin. The lesson was written down and then not carried to the other two call sites.

## Fix

Both call sites now test tile-alignment (`% 8`) instead of equality with zero:

* `tools/extract/check_extraction.py` — deleting the skip was the entire change. The enemies
  fixture passes: 20480 pixels compared, 292/320 cells identical, the 28 that differ being 6
  clusters of real sprites. Denominator went from 1 fixture/1 map to 2 fixtures/2 maps.
* `src/probe/room_harvest.cpp` — needed the wrapped offset too (`tx0 = SCX/8`, `& 31`). On a
  4000-frame dx.state run the palette column went from 3 of 6 rooms to 6 of 6, and
  `dx_attrs.py --harvest-check` scores the 6 new room-visits 480/480 against the ROM prediction,
  so the recovered columns are correct and not merely present. Corpus 88 -> 94 room-visits.

Recorded as claim C044.

## The blind spot this exposed, which is NOT fixed

Mutation-tested on the newly-enabled fixture: an off-by-one-tile graphics offset and a quadrant
swap are both rejected, but a SINGLE wrong metatile PASSES — its 4 differing cells hide under the
28 the sprites already contribute. That is not a threshold to tighten; tightening it would fail
every frame with a character in it. It is the sprite noise floor. The gate now PRINTS its own
sensitivity on every pass rather than implying it found nothing wrong. Closing it properly means
excluding the cells OAM says a sprite covers, which would let the tolerance drop to zero — the
state dump already carries OAM, so it is possible and simply not built.

## The transferable lesson

A SKIP is a negative result, and it must carry its denominator like any other. 'pixel check:
SKIPPED' read for months as 'cannot be done here' when it meant 'nobody checked whether it could'.
Three sessions were spent trying to satisfy the skip's stated precondition instead of testing it.
When a gate declines to run, the next question is whether its reason is true — try it and look.

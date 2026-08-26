---
id: C096
kind: claim
status: holds
created: 2026-08-26
tags: terrain,ffa,projection,world-map
depends: tools/ffa_contours.py#derive_contours
---

## Claim

FFA map $00 horizontal caps unproject from the source picture as world_z = source_z + level, but flood-filling non-facade cells recovers only 155 elevated cap cells and is not a complete overworld height field.

## Evidence

The FFA-only solver finds 5,358 facade cells but only 155 elevated horizontal cells because ramps,
gates, and passages reconnect most terraces to the 14,967-cell base component. Against AoM floors in
the identity crop, room (7,4) at unchanged z matched 0/20 cells within one height unit while z+level
matched 12/20; full component-median correlation improved from 0.618 to 0.686. The shared full-world
render visibly reduced the FFA-only result to sparse spikes. The user's real runtime render then
falsified the separate claim that a private Vita floor field could stand in for visible terrain:
support-box closure invented giant walls. The +level transform remains available to the explicit
terrain diagnostic and is covered by `room_patterns_tests`; the user's rejected runtime screenshot
proves it is not product world-height authority.

## What would falsify it

An FFA-only solver derives the broad passable terraces through ramp/gate semantics and matches the connected source map without external height reference, or a projection oracle disproves the +level transform.

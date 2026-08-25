---
id: C091
kind: claim
status: holds
created: 2026-08-25
tags: hd2d,vine,terrain
---

## Claim

A vine run's climb contract — mount level, dismount level, and usable span — is underdetermined by the vine art run plus static support geometry. Stacked supports put two real levels on one cell (map $00 cell (72,39) carries the level-4 dismount terrace under a level-6 cap), so no static rule selects the level the committed links encode. Scoring the art-run + support-height derivation against the hand-authored (7,5)/(7,6) oracle: 0 of 2 scoreable runs match within 0.75 cell (derived 0-6 vs committed 0-4; derived 5-11 vs committed 3-5); the third run sits flat on its own support. Climb links therefore remain authored overlays; the generator diagnoses and reports the comparison every run instead of emitting.

## Evidence

tools/generate_world_terrain.py derive_vine_climbs + load_committed_climbs; regeneration output 'vine climbs: 17 straight run(s) from 94 vine cell(s), 6 derivable, 8 without an elevation span, 3 on committed-overlay vines (0 match, 2 differ), 19 cell(s) in non-linear runs skipped'. Runtime map-space climb mechanism (MM-map.terrain climb directives distributed to room views) is separately tested in tests/fixtures/terrain_map_climbs.

## What would falsify it

a derivation rule that reproduces every committed climb link's levels and spans across all maps from the ROM art runs and static supports alone, or a live trace showing the ROM itself constrains vine mount/dismount to specific support levels

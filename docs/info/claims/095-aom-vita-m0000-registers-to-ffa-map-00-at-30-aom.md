---
id: C095
kind: claim
status: holds
created: 2026-08-26
tags: terrain,aom,vita,registration,world-map
depends: tools/compare_world_geometry.py#main
---

## Claim

AoM Vita M0000 registers to FFA map $00 at 30 AoM units per FFA cell with identical X/Z origin and orientation; its 17th room row is appended south and is cropped, not inserted as an offset.

## Evidence

All 272 SCol cells decode to a 16x17 rectangle. Across 20,480 FFA cells, identity facade registration scored IoU 0.42447 and balanced accuracy 0.74035; the proposed +8-cell Z shift scored 0.26871 and 0.59314. Every FFA row independently chose the same-numbered AoM row; monotone 16-to-17 alignment skipped row 16. tools/compare_world_geometry.py applies AoM/30 and one shared View.

## What would falsify it

A complete M0000 decode or a whole-map facade comparison scores a different scale, rotation, origin, or skipped row better than identity under the same 20,480-cell denominator.

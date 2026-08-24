---
id: C085
kind: claim
status: holds
created: 2026-08-24
tags: terrain,inference
depends: src/world/outdoor_metatile_classes.def
---

## Claim

FFA cliff runs can encode relative height without an explicit ROM height table

## Evidence

The outdoor tileset has oriented wall/corner facade metatiles and climb-vine runs placed continuously across the 16x16 room map. Counting signed cliff crossings can accumulate relative terrace levels even though the ROM contains no explicit numeric height field. The current implementation selects AoM collision as the offline oracle, so this claim records feasibility and corrects falsified C022 rather than asserting that the FFA-only backend is already implemented.

## What would falsify it

A concrete map-/usr/bin/zsh cycle yields contradictory accumulated heights when every oriented cliff crossing is interpreted consistently, proving cliff-run counting cannot define a coherent relative field.

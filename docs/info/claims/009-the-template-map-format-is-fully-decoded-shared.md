---
id: C009
kind: claim
status: holds
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py
---

## Claim

The template map format is fully decoded: shared layout, door table, and per-room overrides.

## Evidence

Template rooms decode EXACTLY against the running game — 3/3 harvested template rooms at 80/80, and 15/15 harvested rooms overall at 1200/1200 cells. The door pass reads a 3x4x2 metatile table at room_addr+6 (base pinned by disassembling the PUSH DE/PUSH HL then POP DE/POP HL swap at bank00:255d) and writes two cells per door via doorMetatileLocation.

## What would falsify it

any harvested room decoding below 80/80

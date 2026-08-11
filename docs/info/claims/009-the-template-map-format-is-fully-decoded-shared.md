---
id: C009
kind: claim
status: falsified
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py
falsified_on: 2026-08-11
---

## Claim

The template map format is fully decoded: shared layout, door table, and per-room overrides.

## Evidence

Template rooms decode EXACTLY against the running game — 3/3 harvested template rooms at 80/80, and 15/15 harvested rooms overall at 1200/1200 cells. The door pass reads a 3x4x2 metatile table at room_addr+6 (base pinned by disassembling the PUSH DE/PUSH HL then POP DE/POP HL swap at bank00:255d) and writes two cells per door via doorMetatileLocation.

## What would falsify it

any harvested room decoding below 80/80

## FALSIFIED 2026-08-11

Its own falsifier — 'any harvested room decoding below 80/80' — has fired and was left holding. tools/coverage.py reports map $04 room (4,0) and map $06 room (3,1) both at 78/80, differing on the same two cells (4,7) and (5,7): ROM $42/$43 where the game has $52/$53. Both maps are encoding 1 (template). The claim's evidence ('3/3 harvested template rooms at 80/80') is also simply superseded: eight template room-visits are on file now and two are wrong. The frontier's own template-maps step is honestly re-partial for exactly this door, so the ledger and the frontier disagreed and the ledger was the one that was wrong. WHAT STILL HOLDS: the template format decodes, and 6 of 8 template room-visits are exact. 'Fully decoded' is the overreach — the door-value path is not, and the likely cause is recorded in the template-maps gap (a room entered by SCROLLING passes a real direction to loadRoomMetaTilesTemplated where loadMap passes 0).

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.

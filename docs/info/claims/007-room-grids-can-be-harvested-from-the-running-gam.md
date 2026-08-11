---
id: C007
kind: claim
status: falsified
created: 2026-08-06
tags: extraction,tooling
depends: src/main.cpp, tools/extract/ffa_rom.py
falsified_on: 2026-08-11
---

## Claim

Room grids can be harvested from the running game automatically, and every RLE room so harvested matches the ROM decoder exactly.

## Evidence

ffa --load-state ... --wander --harvest over 120k frames collected 8 distinct rooms across maps $00, $03, $07, $0e. All 7 RLE rooms matched the ROM decode 80/80; the template room was refused. Includes map $0e, which no hand-made fixture covered.

## What would falsify it

a harvested RLE room matching at less than 80/80, or the harvest returning fewer rooms than maps visited (which would mean the stability filter is dropping real rooms)

## FALSIFIED 2026-08-11

Its own falsifier — 'a harvested RLE room matching at less than 80/80' — has fired and was left holding. tools/coverage.py reports map $01 room (4,7) at 79/80 right now: cell (9,5), ROM $49 vs game $6c. Map $01 is encoding 0, i.e. RLE. The divergence itself was never hidden — it is written down in the map-extract gap and has been known for some time — so the failure here is purely the ledger's: nobody came back and re-scoped the claim when the counter-example landed, which is the one job a claim ledger has. WHAT STILL HOLDS, and is worth keeping: room grids CAN be harvested from the running game and the RLE decoder agrees with them on 49 of 52 room-visits. The overreach is the word 'every'. Superseded in scope by the map-extract frontier step, which names the three divergent rooms.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.

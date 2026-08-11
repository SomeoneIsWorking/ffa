---
id: C024
kind: claim
status: holds
created: 2026-08-11
tags: dx,maps,authoring
depends: tools/coverage.py, tools/extract/ffa_rom.py#decode_template_room
---

## Claim

The DX image lays out rooms with the same metatile INDICES as the base ROM, so authoring keyed by index transfers between the two

## Evidence

tools/coverage.py decodes every harvested room from the BASE ROM and compares it with what the running game loaded: 49 of 52 room-visits are byte-identical across 80 cells, and 50 of those visits were on the DX image. The 3 that differ are overlay cells (two are the south door pair (4,7)+(5,7)), not a DX difference — the same cells are rewritten after loading on either image. Map $0d room (0,5) was checked directly: 80/80 identical between the DX harvest and the base decode. The DX patch does edit metatile TABLES in bank 08 (what a metatile is made of), which is a different thing from the room streams' indices.

## What would falsify it

a harvested DX room whose 80 indices differ from the base ROM decode in a cell that is not an overlay cell — tools/coverage.py --check reports exactly this, so walking new rooms on DX keeps testing it

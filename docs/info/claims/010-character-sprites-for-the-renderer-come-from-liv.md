---
id: C010
kind: claim
status: falsified
created: 2026-08-06
tags: render,sprites
depends: tools/extract/compose_sprites.py, src/main.cpp
falsified_on: 2026-08-22
---

## Claim

Character sprites for the renderer come from live OAM+VRAM, not static ROM extraction.

## Evidence

compose_sprites.py rebuilt all 6 on-screen characters of the enemies fixture — 12 OAM entries grouped into six 16x16 images with correct colour-0 transparency, matching the 6 entities the state view reports and the 6/6 OAM cross-check. Static resolution is not possible without reproducing the upload: metasprite tile numbers index VRAM slots the game allocates at runtime.

## What would falsify it

composed character count diverging from the state view's on-screen entity count, or a composed sprite coming out blank (colour 0 everywhere)

## FALSIFIED 2026-08-22

2026-08-22: the shipping actor path no longer reads or groups OAM. NativeActorState latches setMetaspriteForObject table selections per semantic object; OAM remains only in extraction tools and the explicit headless differential oracle. VRAM still supplies the original tile pixels.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.

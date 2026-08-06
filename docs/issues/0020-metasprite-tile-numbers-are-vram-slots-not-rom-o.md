---
id: 20
title: Metasprite tile numbers are VRAM slots, not ROM offsets
status: resolved
symptom: NPC metasprite tables hold tile numbers like $40/$42 that do not index bank 0A's sprite sheets
tags: sprites,render,design
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** each enemy's 128-byte sheet (bank 0A, e.g. gfxEnemyMyconid) is uploaded to whichever VRAM slot is free, and the metasprite's `[attr, tile1, tile2]` entries refer to that slot. The mapping is runtime state.

**Consequence for the renderer:** do NOT try to resolve metasprites statically — it would mean reproducing the game's VRAM allocator. Read OAM instead; it holds the answer the game already computed. tools/extract/compose_sprites.py does this and rebuilds every on-screen character.

**The architectural split this settles:** world geometry (maps, metatiles, tilesets) is STATIC and extracted from the ROM; characters are LIVE and read from OAM+VRAM. Static sprite sheets stay relevant only for authoring HD replacements later.

**Format notes:** NPC metasprite tables are 12 entries of `[attr, tile1, tile2]` — 4 standing directions, 4 stepping, 4 special poses. Sprites are 8x16 mode, so a 16x16 character is 2 OAM entries and tile indices step by 2. The player is different: playerMetaspriteTable holds attributes only, with tiles in a separate playerTileNumbers table.

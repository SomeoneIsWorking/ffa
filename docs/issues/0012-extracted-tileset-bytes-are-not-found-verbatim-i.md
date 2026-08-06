---
id: 12
title: Extracted tileset bytes are not found verbatim in VRAM
status: resolved
symptom: Searching guest VRAM for the 4 KiB tileset blob finds nothing; only 53 of 256 individual tiles appear, at scattered slots
tags: extraction,gfx,dead-end
created: 2026-08-06
updated: 2026-08-06
---

**Not a bug, and not a useful oracle.** The game uploads only the tiles a room needs, into dynamically allocated VRAM slots, so metatile tile indices are ROM-relative and VRAM layout does not mirror the ROM blob.

**Don't** try to verify tile graphics by matching ROM against VRAM. **Do** render the room from the decoded tileset and compare pixels against the machine's picture — but only where scroll is (0,0), otherwise the screen is a window into a scrolled tilemap and the comparison is meaningless. check_extraction.py skips the pixel check and says so when scroll is non-zero.

---
id: 11
title: Map header gfx pointer decodes to bank 0B when it is actually 0C
status: resolved
symptom: Map $00's tileset resolved to 0b:0000, an address no bank pointer can have
tags: extraction,maps
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** the MAP_HEADER macro stores `dw (gfx) - ($4000 * (BANK(gfx) - $0B))`. I read that as 'bank 0C lands ABOVE $8000' when it is the opposite: bank 0B keeps its $4000-$7fff address, and bank 0C has $4000 SUBTRACTED, so it lands BELOW $4000.

**Correct rule:** stored < $4000 -> bank 0C, addr = stored + $4000. Otherwise bank 0B, addr = stored.

**How it was caught:** checking the decoded pointers against rom.sym instead of trusting a render. Map $00 stores $0000 and tilesetGfxOutdoor is at 0c:4000; map $07 stores $4000 and tilesetGfxTitle is at 0b:4000. All five tilesets then resolved to their real symbols. A rendered image would have looked wrong but not told me why.

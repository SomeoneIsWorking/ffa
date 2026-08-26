---
id: 80
title: The contact-sheet tool cannot render a contiguous room region
status: resolved
symptom: Inspecting one room and its neighbors requires nine GPU runs or an unordered representative-room sheet instead of one connected map image
tags: extraction,map,visualization,tooling
created: 2026-08-26
updated: 2026-08-26
---

The existing contact_sheet.py selects representative rooms across maps and packs them by selection order. It already owns verified CPU room rendering and DX colour, but has no map-region mode that preserves world coordinates. Extend that owner with a contiguous map mode rather than adding a second room decoder or stitching GPU screenshots.

### Resolution (2026-08-26)
Extended the existing verified CPU contact-sheet owner instead of creating another decoder. Connected mode accepts --map for a full world-coordinate image and --center X,Y --radius N for a bounded region; map 00 room (7,4) radius 1 produced 9/9 rooms at 480x384, and full map 00 produced 256/256 rooms at 2560x2048. The selftest proves deliberately different pixels survive both sides of a room seam and rejects missing, negative, and out-of-map bounds; the negative real run exited 2 and wrote nothing. Representative mode still scanned 1100 rooms with 0 decode failures, and the complete verifier passed 25/25 plus 16/16 application selftests and clang-tidy.

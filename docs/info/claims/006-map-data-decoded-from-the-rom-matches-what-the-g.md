---
id: C006
kind: claim
status: holds
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py#decode_room_tiles, tools/extract/check_extraction.py#main
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

Map data decoded from the ROM matches what the game's own loader produces, and rooms rendered from the extracted tileset are pixel-identical to the machine's picture.

## Evidence

scripts/check-extract.sh: map $00 room (6,6) 80/80 metatile indices identical to wRoomTiles; map $01 room (4,7) 75/80 with 5 cells on a tracked divergence list. Pixel comparison at scroll 0 over 20,480 pixels leaves a single 16x16 differing cluster — the player sprite. Gate fails on an unlisted divergence AND on a stale list entry; both verified.

## What would falsify it

any cell differing without a recorded reason, a known-divergence entry that stops occurring, or differing pixels clustering into more than a few sprite-sized blocks (which would mean a tile decode is wrong rather than a sprite overlaying it)

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12 under the STRICTER gate: ./scripts/check-extract.sh now runs the pixel comparison on BOTH fixtures (it previously skipped one) and with zero tolerance via OAM sprite-cover exclusion. enemies map $00 room (6,6): 80/80 metatile indices identical to the game's own wRoomTiles, 292 of 320 cells pixel-identical, all 28 differing cells under a sprite. ingame map $01 room (4,7): 75/80 with 5 on the known-divergence list, 316 of 320 identical, all 4 differing under a sprite.

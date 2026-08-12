---
id: C038
kind: claim
status: holds
created: 2026-08-12
tags: dx
depends: tools/extract/dx_attrs.py
reconfirmed: 2026-08-12
verified_at: 2026-08-12 04:52:34
---

## Claim

The DX BG palettes are ROM data keyed by the SAME selector as the attribute page: the scene's 8 BG palettes (4 colours each, BGR555) are the 64 bytes at bank $10, $4100 + selector * $40. With this and C037, everything needed to colour a room — palette indices AND the RGB behind them — comes from (map, roomX, roomY) and the ROM.

## Evidence

Found by dumping CGB palette RAM and searching the DX image for its 64 bytes: scene at room (11,9) selector $09 -> bank $10:$4340, scene at room (7,5) selector $01 -> bank $10:$4140, giving addr = $4100 + sel*$40. Byte-identical on 6/6 scenes via tools/extract/dx_attrs.py --palettes. DISCRIMINATING, unlike the attribute page: all 32 selectors yield DISTINCT 64-byte blocks and the two seen in play differ in 38 of 64 bytes, so a match is evidence. Negative control: checking one scene's ROM block against the OTHER scene's palette RAM scores 26/64 and exits 1.

## What would falsify it

a scene whose CGB BG palette RAM is not byte-identical to bank $10's block for its selector — in particular a map other than $00, or a scene that programmes palettes mid-room (a fade, a flash). Note the check reads palette RAM AFTER the frame, so an effect in progress would show as a partial match.

## Re-confirmed 2026-08-12

Map $03 room (4,1), selector page $0a: 64/64 palette bytes byte-identical to CGB palette RAM. A second map, and a selector not previously exercised.

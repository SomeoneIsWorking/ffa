---
id: C008
kind: claim
status: holds
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py#decode_template_room
reconfirmed: 2026-08-12
verified_at: 2026-08-12 07:36:23
---

## Claim

Template-encoded maps are one shared room layout plus a short per-room override list.

## Evidence

A template map holds ONE RLE stream at room_addr+4; room entries at +4+$1a (stride 4: dw script, dw room data); room data is 4 door bytes then (metatile, row<<4|col) pairs ended by a value with bit 7 set. Measured against three rooms harvested from the running game (maps $02/$03/$04): template alone 59/80, with overrides 74/80 on every one.

## What would falsify it

any harvested template room scoring below 74/80, or the remaining shortfall not being exactly the door cells (3 doors x 2)

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: ./scripts/check-extract.sh green. NOTE THE LIMIT HONESTLY — check_extraction.py SKIPS template-encoded maps outright ('a decode attempt scored 1/80 against this very room; chance is 33/80'), so neither fixture exercises decode_template_room and this gate does NOT re-verify the claim's decode. What is re-verified is that nothing regressed in the shared decoder path around it. The claim's own evidence rests on harvested rooms, and dx_attrs.py --harvest-check covers template maps $02/$03/$04/$06 among its 94 room-visits at 7492/7520.

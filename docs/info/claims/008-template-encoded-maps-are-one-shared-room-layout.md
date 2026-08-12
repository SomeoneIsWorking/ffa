---
id: C008
kind: claim
status: holds
created: 2026-08-06
tags: extraction,maps
depends: tools/extract/ffa_rom.py#decode_template_room
reconfirmed: 2026-08-12
verified_at: 2026-08-12 08:39:46
---

## Claim

Template-encoded maps are one shared room layout plus a short per-room override list.

## Evidence

A template map holds ONE RLE stream at room_addr+4; room entries at +4+$1a (stride 4: dw script, dw room data); room data is 4 door bytes then (metatile, row<<4|col) pairs ended by a value with bit 7 set. Measured against three rooms harvested from the running game (maps $02/$03/$04): template alone 59/80, with overrides 74/80 on every one.

## What would falsify it

any harvested template room scoring below 74/80, or the remaining shortfall not being exactly the door cells (3 doors x 2)

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12: ./scripts/check-extract.sh green. NOTE THE LIMIT HONESTLY — check_extraction.py SKIPS template-encoded maps outright ('a decode attempt scored 1/80 against this very room; chance is 33/80'), so neither fixture exercises decode_template_room and this gate does NOT re-verify the claim's decode. What is re-verified is that nothing regressed in the shared decoder path around it. The claim's own evidence rests on harvested rooms, and dx_attrs.py --harvest-check covers template maps $02/$03/$04/$06 among its 94 room-visits at 7492/7520.

## Re-confirmed 2026-08-12

GREATLY WIDENED 2026-08-12. The original evidence was three harvested rooms on maps $02/$03/$04 (template alone 59/80, with overrides 74/80). tools/extract/check_harvest_grids.py now scores the decoder against the 80 metatile indices the GAME loaded on EVERY harvested room-visit: template-encoded maps come to 2074/2080 cells across five maps ($02 320/320, $03 240/240, $04 476/480, $06 158/160, $0d 880/880). The whole corpus, both encodings, is 15629/15680 over 196 room-visits, 52 distinct rooms, 10 maps, 0 unparsable lines. The only template failures are FOUR cells: the south door pair $42/$43 where the game has $52/$53 in map $04 room (4,0) and map $06 room (3,1) — that is issue #43 and nothing else. So the format described here holds on every template room real play has reached, with one known door-value exception.

## Re-confirmed 2026-08-12

RE-VERIFIED 2026-08-12 after decode_template_room gained the entry_dir parameter (claim C047). check_harvest_grids.py now scores TEMPLATE-encoded maps at 2080/2080 cells across five maps — $02 320/320, $03 240/240, $04 480/480, $06 160/160, $0d 880/880 — with the two formerly-failing rooms reported as explained at entry_dir $4 rather than as divergences. Whole corpus both encodings 15635/15680 over 196 room-visits, 52 distinct rooms, 10 maps, 0 unparsable lines. The format described by this claim now has NO unexplained failure in the corpus.

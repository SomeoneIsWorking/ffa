---
id: I021
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

tools/extract/contact_sheet.py — connected maps and representative rooms in one CPU-rendered picture

## Validated by

Renders N representative rooms per map or a contiguous map/region into one PNG straight from the ROM, in derived DX colour. Representative validation remains 32 rooms across 16 of 16 maps, 1100 rooms scanned while picking, 0 decode failures. VALIDATED AGAINST THE GAME ITSELF, not by eye alone: two cells checked against SameBoy's own screenshot of the same room reached with --goto-script score 20141 of 20480 pixels identical (98.3%) on map $09 (4,2) and map $08 (4,4), with the residual 339 px under sprites. That comparison caught the 5-bit expansion bug (issue #56). The connected-map extension uses that same renderer and decoder: its selftest composes two rooms with deliberately different edge pixels and proves both sides survive at the exact seam, accepts full-map and centered-region bounds, and rejects missing/negative/out-of-map bounds. A real map-$00 radius-1 crop centered on room (7,4) decoded 9/9 rooms into the required 3x3, 480x384-pixel image. It REFUSES rather than misleading: exit 2 on a missing ROM, an out-of-map region, or any room rendering to unexpected dimensions, and every run reports the requested and decoded room denominators. WHAT IT STRUCTURALLY CANNOT SEE: it draws source ROOM art, not the diorama — no heights, models, or sprites — so a placement or shape defect will not appear in it, and it is not a substitute for the GPU sweep that claim C056 rests on.

## Known failure modes

(none recorded yet)

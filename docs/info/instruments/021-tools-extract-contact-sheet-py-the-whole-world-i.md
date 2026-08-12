---
id: I021
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

tools/extract/contact_sheet.py — the whole world in one CPU-rendered picture, no GPU

## Validated by

Renders N rooms per map into one PNG straight from the ROM, in derived DX colour. 32 rooms across 16 of 16 maps, 1100 rooms scanned while picking, 0 decode failures. VALIDATED AGAINST THE GAME ITSELF, not by eye alone: two of its cells were checked against SameBoy's own screenshot of the same room reached with --goto-script, scoring 20141 of 20480 pixels identical (98.3%) on map $09 (4,2) and map $08 (4,4), the residual 339 px being the sprites a ROM render structurally cannot have — the same count on both rooms. That comparison is what caught the 5-bit expansion bug (issue #56): before it, the score was 86.6% with 2414 pixels off by exactly 1 in each channel. It REFUSES rather than misleading: exit 2 on a missing ROM, exit 2 if any room renders to unexpected dimensions (a bytearray slice assignment resizes silently on a length mismatch, which had already produced a PNG whose header said 1920x1536 over 1408 rows of data and reported success), and it prints rooms scanned, decode failures, and maps represented every run. WHAT IT STRUCTURALLY CANNOT SEE: it draws the ROOM, not the diorama — no heights, no models, no sprites — so a placement or shape defect will not appear in it, and it is not a substitute for the GPU sweep that claim C056 rests on.

## Known failure modes

(none recorded yet)

---
id: 26
title: DX-loaded rooms can be compared against base-ROM decoding
status: resolved
symptom: Unclear whether room mismatches on the DX image mean a decoder bug or a DX edit
tags: dx,extraction,technique
created: 2026-08-06
updated: 2026-08-06
---

Checked by bucketing the IPS records per bank: the DX patch touches banks 00-04, 08, 09-0d and the new banks above 0x10, but **not banks 05, 06 or 07** — which is where all room tile streams live. So room data is byte-identical to the base ROM and a DX harvest is valid ground truth for the decoder.

It DOES touch bank 08 (13 records: one in the map headers at 08:4053, the rest in the metatile tables) and banks 0b/0c (tilesets). So metatile GRAPHICS and some metatile definitions differ on DX — do not compare rendered pixels between the two — but the grids of metatile indices are shared.

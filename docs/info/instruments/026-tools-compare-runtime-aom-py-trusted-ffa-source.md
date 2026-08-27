---
id: I026
kind: instrument
status: DISTRUSTED
created: 2026-08-27
distrusted_on: 2026-08-27
---

## Instrument

tools/compare_runtime_aom.py — trusted FFA source | actual runtime PNG | exact AoM active-room SMDL visual compositor

## Validated by

Selftest preserves two deliberately different RGB panels and accepts exactly one named active-room mesh while rejecting zero and duplicate matches. A real M0000_07_04 run scanned 9,886 archive entries and retained all 578 triangles. Trusted only for provenance/selection and visual falsification; it cannot score unregistered FFA/AoM geometry.

## Known failure modes

Room naming establishes which AoM mesh was active, not pointwise semantic correspondence with FFA.
Different layouts cannot be converted into an automatic geometry score without independent landmark
registration. The compositor also does not assess collision, traversal, materials, or texture
faithfulness.

## DISTRUSTED 2026-08-27

The user falsified its denominator: selecting only M0000_07_04 showed the northern island while the corresponding southern islands live in M0000_07_05 and M0000_07_06. All 578 selected triangles survived clipping, so the omission was the exactly-one-room ownership rule, not raster occlusion.

> Every result this instrument produced is suspect until it is re-validated.

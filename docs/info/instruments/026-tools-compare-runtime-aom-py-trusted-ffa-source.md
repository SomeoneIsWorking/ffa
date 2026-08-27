---
id: I026
kind: instrument
status: trusted
created: 2026-08-27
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

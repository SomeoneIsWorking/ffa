---
id: I025
kind: instrument
status: DISTRUSTED
created: 2026-08-26
distrusted_on: 2026-08-27
---

## Instrument

tools/compare_world_geometry.py

## Validated by

The selftest proves one shared View makes identical normalized geometry byte-identical, a one-cell displacement differs, and an elevated FFA source cell unprojects from z=3 to world z=7 at level 4. The real Vita run decoded 272/272 collision cells, cropped 74,274 source triangles to 72,096, and compared the former 145,224-quarter-voxel terrain hypothesis under the same 1000x750 View.

## Known failure modes

The AoM collision panel is geometry, not a Vita framebuffer or textured SMDL render. The diagnostic
preview losslessly repacks occupied quarter-cell voxels into boxes, so continuous reference
slopes appear as stair steps. Three complete FFA room topologies deliberately override collision and
therefore remain expected residuals. A run without `--ffa-terrain` compares the sparse FFA-only
contour result instead of an explicit terrain hypothesis and must identify that source in its report.

## DISTRUSTED 2026-08-27

Its shared View and registration checks are valid, but its private-runtime support preview treated sampled floors as boxes and was used as acceptance evidence for a runtime whose FFA-textured closure walls look radically unlike AoM. It cannot validate visible runtime geometry.

> Every result this instrument produced is suspect until it is re-validated.

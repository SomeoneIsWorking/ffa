---
id: I026
kind: instrument
status: trusted
created: 2026-08-27
---

## Instrument

tools/generate_aom_world_mesh.py

## Validated by

Selftest proves versioned map/room identity and exact stream size; the real map-00 run decoded 272/272 SMDLs into 256/256 separate private room streams, the C++ decoder rejects wrong counts/non-finite fields, and runtime room (7,4) selected one stream whose silhouette matches the AoM room harness while the deliberately merged and mosaicked variants visibly differed.

## Known failure modes

The cache currently preserves position/topology but not SMDL materials, UVs, or textures. It covers
only the evidenced M0000↔FFA map-$00 registration. The runtime selects one active room exactly as the
AoM harness does; it cannot certify a simultaneously connected room mosaic because AoM room meshes
are overlapping, mutually exclusive states.

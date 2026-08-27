---
id: I030
kind: instrument
status: trusted
created: 2026-08-28
---

## Instrument

tools/compare_aom_world_cache.py

## Validated by

Selftest accepts an exact encode/decode round-trip and rejects a deliberately changed vertex. Real M0000 validation scanned 9,886 source entries, matched 272/272 visual and collision rooms, compared 146,346 visual plus 75,143 collision triangles, found zero values beyond 1e-5 (maximum float32 residual 7.48599e-06), and produced a shared-view source/cache raster with only 126 differing RGB bytes at 960x720.

## Known failure modes

(none recorded yet)

---
id: I024
kind: instrument
status: trusted
created: 2026-08-26
---

## Instrument

tools/render_aom_connected_map.py

## Validated by

The selftest renders overlapping near/far triangles and rejects an empty preview. The discriminating
Vita run scans 9,886 entries, decodes all 272/272 M0000 meshes before clipping, and finds 25 authored
meshes intersecting the nominal 9-cell window around `(7,5)`. The old filename-selected path found
only nine, so the instrument has demonstrated the other answer its ownership fix was meant to expose.

## Known failure modes

This is an untextured, double-sided geometry view, not a Vita framebuffer oracle; hidden visual
surfaces may remain visible without the game's materials and culling. Individual room meshes can
span several filename cells, so the tool decodes the complete map and then clips by authored world
coordinates. It does not apply room-origin translation because static SMDL vertices already include it.

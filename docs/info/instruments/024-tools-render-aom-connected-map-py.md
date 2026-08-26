---
id: I024
kind: instrument
status: distrusted
created: 2026-08-26
---

## Instrument

tools/render_aom_connected_map.py

## Validated by

The selftest proves projection and clipping mechanics, and the real run decodes 272/272 meshes.
However, the user's runtime image and the AoM room harness demonstrated that the ownership premise
was wrong for runtime acceptance: room `(7,4)` loads only `M0000_07_04`; including spatially
intersecting `M0000_07_03` also draws a mutually exclusive plateau at Y=1020.

## Known failure modes

This is an untextured connected mosaic, not a Vita framebuffer or room-streaming oracle. It clips
each room state to its nominal cell to avoid overlap, but AoM draws the whole selected room mesh and
does not compose this mosaic. It remains useful for seam diagnostics only. Static SMDL vertices
already contain world coordinates, so no room-origin translation is applied.

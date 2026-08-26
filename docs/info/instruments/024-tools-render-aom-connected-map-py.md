---
id: I024
kind: instrument
status: trusted
created: 2026-08-26
---

## Instrument

tools/render_aom_connected_map.py

## Validated by

The selftest renders overlapping near/far triangles and rejects an empty preview; the Vita run scans 9,886 entries, decodes 9/9 requested meshes, and 4,035 of 5,942 triangles reach the preview.

## Known failure modes

This is an untextured geometry view, not a Vita framebuffer oracle. Individual room meshes can span
several filename cells; the tool clips them to the requested world-coordinate window. It does not
apply room-origin translation because static SMDL vertices already include it.

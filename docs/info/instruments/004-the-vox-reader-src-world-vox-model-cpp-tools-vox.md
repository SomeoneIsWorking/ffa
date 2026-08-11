---
id: I004
kind: instrument
status: trusted
created: 2026-08-11
---

## Instrument

the .vox reader (src/world/vox_model.cpp) + tools/vox/weave.py

## Validated by

--selftest feeds the reader a file built in memory that it MUST read, and checks the two things a plausible-but-wrong reader gets wrong: the RGBA chunk's off-by-one (entry i is palette index i+1) and which voxel the occupancy grid puts where. It also checks three refusals — empty, wrong magic, truncated — so a reader that accepts anything is caught. CAVEAT, and it is the important one: the reader and the writer are BOTH this project's own and were written from the same reading of the format, so they agree with each other by construction. Neither has yet been checked against a file MagicaVoxel itself wrote or read. Opening data/diorama/voxels/stool.vox in MagicaVoxel is that check and has not been done.

## Known failure modes

(none recorded yet)

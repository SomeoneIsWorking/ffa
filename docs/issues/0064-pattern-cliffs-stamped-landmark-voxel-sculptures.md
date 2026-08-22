---
id: 64
title: Pattern cliffs stamped landmark voxel sculptures into every cell
status: resolved
symptom: The diorama lagged badly and flooded the log with model surface voxels outside authored artwork coverage warnings.
tags: render,performance,diorama,patterns,voxel,warnings
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

The reusable pattern synthesizer treated each detected one-cell cliff as one of the old room-specific cliff `.vox` sculptures. The ledge assets are 32 pixels wide because each originally represented a hand-authored two-cell landmark group; the pattern path placed them in a 16-pixel, 1x1 footprint independently for every cliff cell. Half the model lay outside the painter coverage, and the radius-two connected stream multiplied the dense surfaces across 25 rooms.

## Resolution

Pattern cliffs now use the existing semantic wall primitive: a row-grouped fixed +Z upright plane at the front cell edge, with its ground quad raised to level one as the cap. A Tree / Cliff / Land match puts the tree artwork on that cap and retains the separate level-one tree prop. Pattern scenes carry explicit provenance, so their deliberate unmatched-flat coverage is channel-gated debug output; exact scene omissions remain warnings. The now-unreferenced landmark cliff models and source plans were removed.

## Evidence

The same `--dx --rom-room 00:5,6` radius-two stream changed from 6,488,154 terrain vertices, 1,264,253 model faces, 185 warnings, and 559,780 KiB peak RSS to zero warnings, 233,374 model faces, and 214,892 KiB peak RSS. A live 180-frame no-vsync run built the connected world once, printed zero warnings, and completed in 3.90 seconds including startup. The pattern test derives the exact terrain count from 80 ground cells plus one wall plane and proves both tree models still occupy the original and composite cells.

## What would reopen this

A detected cliff requests a room-specific multi-cell voxel model, a 25-room stream reports any out-of-footprint model warning, an unchanged live scene rebuilds the connected set more than once, or Tree / Cliff / Land loses either the raised tree-art cap or the same-cell tree volume.

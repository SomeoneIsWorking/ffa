---
id: 58
title: Title screen was rendered as terrain and wildcard wall stood its sword upright
status: resolved
symptom: ./run.sh starts with the title or menu laid on the diorama floor and one logo/sword tile standing up like bogus extrusion
tags: hd2d,render,title,shapes,wildcard
created: 2026-08-20
updated: 2026-08-20
---

## Root cause

The shipping renderer looked up every cell through a map/metatile-wide `shapes.txt` classifier.
That classifier had no room or screen identity, so a tile index used by the title/logo inherited a
world-object placement. The same mechanism also treated every occurrence of a cliff-looking index
as one generic slab, including castle artwork.

## What was tried / dead ends

Gating the alternate view on `wMainGameState == $00` hid the symptom by switching back to the 2D
view during titles, menus and dialogue. The user requires the selected diorama view to remain
selected everywhere, so the gate and its tests were removed.

## Resolution

### Resolution (2026-08-20)
Root cause: the shipping renderer applied a map/metatile-wide shapes.txt classifier to every BG tilemap, including UI screens, and the same tile IDs described unrelated pictures in different rooms. The rejected fix was gating the diorama on wMainGameState; the user requires the selected view to remain active everywhere. Resolution: the shipping mesh path now ignores the global classifier and uses only exact per-room/per-cell .scene entries, with all unspecified cells flat. The title therefore has no wildcard sword/wall promotion, while the selected diorama view persists. The cliff slab assets were removed.

---
id: 66
title: Attacking pans the diorama camera
status: resolved
symptom: Pressing attack changes the connected-world camera target even though the player entity has not moved.
tags: camera,oam,sprites,gameplay
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

`build_sprite_batch()` assigned OAM pieces to the player entity but still computed the group world anchor from the changing OAM bounding box. Sword/attack pieces expanded or shifted that box, so `LiveScene::rig` followed animation bounds instead of the actor.

## Resolution

Entity-owned groups now anchor to the stable WRAM entity X and foot Y. OAM bounds remain only for sprite offsets, sizing diagnostics, and unmatched fallback groups. A regression adds an east-extending attack sprite and requires player X/Z to remain identical. A real 300-frame attack replay held the player anchor at (5.50,6.00).

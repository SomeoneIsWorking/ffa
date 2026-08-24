---
id: C072
kind: claim
status: falsified
created: 2026-08-22
tags: camera,sprites,combat
depends: src/world/diorama_mesh.cpp#build_sprite_batch
falsified_on: 2026-08-25
---

## Claim

A character's world and camera anchor comes from its stable WRAM entity position; changing attack OAM bounds changes only billboard pixel offsets, not the followed point.

## Evidence

The world test adds an east-extending attack sprite and requires identical player x/z anchors. In a 300-frame enhanced attack run with attacks at frames 30, 90 and 150, the player anchor stayed exactly (5.50, 6.00); the pre-fix run produced 19 anchors spanning x 5.00-5.75 and z 5.00-6.00.

## What would falsify it

an OAM animation changes SpriteBatch player_x/player_z while the entity CharacterLocate position is unchanged

## FALSIFIED 2026-08-25

The live multi-level room disproved the broad camera-anchor statement: the evidence covered only stable WRAM-derived X/Z during attack animation, while terrain-projected Y was used for the billboard but discarded before CameraRig. The camera therefore aimed at level zero on an elevated terrace.

> Anything that cited this claim as proof must be re-checked. Grep the repo for it.

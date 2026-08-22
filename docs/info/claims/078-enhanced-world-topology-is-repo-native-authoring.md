---
id: C078
kind: claim
status: holds
created: 2026-08-22
tags: terrain,authoring
depends: src/world/terrain_layout.cpp#TerrainLayoutLibrary::load, src/app/scene_assets.cpp#SceneAssets::load
reconfirmed: 2026-08-22
verified_at: 2026-08-22 16:12:08
---

## Claim

Enhanced-world topology is repo-native authoring and requires no Adventures of Mana runtime content

## Evidence

TerrainLayoutLibrary loads only data/diorama/terrain/MM-XX-YY.terrain. The first chunk, FFA map 00 room (7,5), records support levels, four grouped facade strips, and five climb links. A source scan finds no AoM path, parser, asset, ROM, or converter reference in src/ or data/; the player supplies only FFA and the optional FFA DX patch.

## What would falsify it

A normal enhanced launch accesses an AoM file or installation, generated AoM conversion enters the shipping data path, or an authored terrain chunk cannot load with all AoM content absent.

## Re-confirmed 2026-08-22

Re-verified after the current SceneAssets/TerrainLayout changes: the final ./run.sh enhanced launch loaded one repo-native terrain chunk and completed 181 frames using only the configured FFA ROM and FFA DX patch. A source/data scan contains no AoM path, parser, ROM, asset, converter, or runtime hook.

## Re-confirmed 2026-08-22

Re-verified after commit c2a1fab: the final enhanced launch completed without any AoM content; TerrainLayoutLibrary loads only repo-native .terrain chunks and a src/data scan contains no AoM runtime path, parser, converter, ROM, or asset reference.

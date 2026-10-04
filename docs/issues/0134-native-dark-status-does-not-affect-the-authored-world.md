---
id: 134
title: Native Dark status does not affect the authored world
status: resolved
symptom: Dark now remaps the player sprite, but the authored 3D world retains its normal background, ambient light, and sun throughout the status.
tags: love,world,status,dark,presentation,S016
created: 2026-08-31
updated: 2026-10-04
state-items: S016
---

Root cause: the source effect has two distinct presentation outputs—OBP1 `$bf` for the player and
BGP `$3f` for the background—but the native status presentation boundary owned only the player
billboard. The authored world had no adapter consuming the authoritative Dark bit, and applying its
policy inside the already-ratcheted session would mix visual rules into orchestration.

### Resolution (2026-08-31) — retired host, superseded

**This resolution describes the retired implementation, not the shipping product.** `love/render/dark_world.lua`
was an owner in that tree and does not exist in the maintained LÖVE product. It is kept because it records
what the evidence was, not because it describes current code; the "Partial resolution" below is what the
product does, and it deliberately reaches the terrain art but **not** the authored 3D mesh.

`love/render/dark_world.lua` owned the authored-world response and was composed as the scene's
`WorldEnvironment`. Since authored 3D colours have no Game Boy palette indices, it does not claim a
literal BGP remap: BGP `$3f` makes three of four source indices darkest, so the adapter retains the
evidenced one-in-four fraction across background colour, ambient energy, and direct-light energy.
Repeated presentation is idempotent, and clearing Dark restores the scene-authored values. The
real production scene proves both states alongside the independent player OBP1 transition.

## LÖVE product status (2026-09-30)

No LÖVE authored-world dark response exists: issue 0151.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Partial resolution (2026-10-04) — the terrain art responds; the authored mesh is an open question

**Done:** the Dark palette now reaches the terrain-art atlas. `TerrainArtGeometry.atlas_colors`
resolves every atlas pixel through the same `StatusPalette.resolve` rule, replacing the GPU adapter's
inline `Palette.FFA` lookup and its hard-coded alpha, and `TerrainArtGpu` keeps one image per
distinct colour table and swaps the mesh texture on change — so Dark is a texture swap, not a
per-frame re-encode.

**Deliberately NOT done, and why.** `TerrainGeometry` and `PropGeometry` colour their vertices from
`LEVEL_COLORS` and the VOX palettes: authored RGB with **no source colour number anywhere in the
data**. BGP `$3f` and OBP1 `$bf` are tables from source colour number to shade number, so they have
no literal claim on those vertices, and applying them would require inventing either a
colour-number reconstruction from authored RGB or a lighting policy. Neither is source-grounded.
The retired C++ tree solved it by retaining "one in four darkest" as an *evidenced fraction* spread
across background colour, ambient and direct light, which is a policy rather than a palette remap.

The selftest asserts this boundary explicitly — across a Dark transition the authored mesh is neither
rebuilt nor repainted, `record.meshes[1]` is the identical object — so a future lighting response
trips it. **Someone with source evidence for how FFA darkens the authored terrain should open that as
its own issue; it was not guessed at here.**

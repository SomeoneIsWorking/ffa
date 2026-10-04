---
id: 133
title: Native Dark status does not change the player palette
status: resolved
symptom: The session stores and expires Dark, but the production player billboard continues to use its normal authorial palette throughout the status.
tags: love,player,status,dark,presentation,S016
created: 2026-08-31
updated: 2026-10-04
state-items: S016
---

Root cause: `love/render/player.lua` prebuilt one texture per source pose and selected only by
direction, walking phase, and Moogle form. It consumed the Stone and Moogle presentation bits but
never the authoritative Dark bit, even though bank00:`setDarkGraphicEffect` writes `$bf` to OBP1
when Dark begins and restores `$d0` when it ends.

### Resolution (2026-08-31)

The billboard now caches normal and Dark variants for every decoded normal/Moogle pose and selects
them from the live status byte. The Dark variant preserves transparency and applies OBP1 `$bf`'s
visible source-index mapping; clearing or expiry returns to the cached normal texture without ROM
access or another decode. Synthetic pixel-index checks and the real production scene prove both
transitions. The separate source BGP `$3f` background response remains an authored-world
presentation gap rather than being approximated here.

## LÖVE product status (2026-09-30)

No LÖVE status palette path exists: issue 0151.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04)

The four Dark operands at bank00 `setDarkGraphicEffect` (`$01f4-$0203`) are decoded at their recorded
ROM offsets and now reach the render path through one rule,
`StatusPalette.resolve(colors, source_colour_number)`, fed by `StatusPalette.BASE` — the host ramp
re-expressed as a shade table (`shade = 3 - n`), which is byte-identical to decoded BGP `$e4` and to
`Palette.FFA[2..4]`. A clear status is therefore pixel-identical to the previous release, which the
selftest proves rather than asserts by hand.

`PlayerRender.colors(pose_set, player)` produces the object colours; `SpriteGeometry.build` resolves
each opaque pixel through the rule instead of indexing `Palette.FFA` directly, and `SpriteGpu:draw`
keys its mesh cache on the interned colour-table identity so Dark changes pixels without changing
the pose. No ROM is read in the render layer, and `resolve` refuses an out-of-range source colour
number rather than defaulting.

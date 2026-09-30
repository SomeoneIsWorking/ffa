---
id: 133
title: Native Dark status does not change the player palette
status: open
symptom: The session stores and expires Dark, but the production player billboard continues to use its normal authorial palette throughout the status.
tags: love,player,status,dark,presentation,S016
created: 2026-08-31
updated: 2026-09-30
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

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

---
id: 131
title: Native Stone status incorrectly forces the standing pose
status: open
symptom: The player billboard forced a standing texture while Stone was active, based on a static misreading of an ineffective source bit clear.
tags: love,player,status,stone,presentation,S016
created: 2026-08-30
updated: 2026-09-30
---

Root cause: the earlier analysis stopped at bank01 `$4982`, where Stone clears bit 4 of register C,
and assumed that bit owned the animation phase. The downstream routine actually forms
`wPlayerAnimation` from register B plus the low-nibble direction; it never reads C bit 4 again. The
native billboard therefore introduced behavior absent from FFA. Proper fix: retain the player's live
walking phase regardless of Stone and prove the complete source routine against the production
billboard for every direction and phase.

### Resolution (2026-09-04)
The differential executes the supplied-ROM sprite routine for all eight Stone direction/phase cases;
each equals the corresponding normal animation and matches the corrected production billboard. The
mutation check rejects the retired forced-standing behavior. Claim C130 records the corrected source
behavior and the real-scene test now proves Stone leaves the moving/Moogle walking phase intact.

## LÖVE product status (2026-09-30)

`love/render/player.lua` selects by facing and walking phase only: issue 0151.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `tools/check_structure.py`, `tools/project_state.py` and `tools/info.py check` are the gate over this entry.

---
id: C046
kind: claim
status: holds
created: 2026-08-12
tags: collision,re,probe
depends: src/probe/collision_check.cpp#observe, src/world/collision.cpp#tile_collision
---

## Claim

The collision oracle now accounts for EVERY call the game makes: modes 0, 1, 2 and 3 verified against real play with zero unpaired captures, and 'mode 0' is the PROJECTILE path, not an unnamed movement mode

## Evidence

Three things were wrong with the oracle's population and all three are fixed. (1) It was filtered to the PLAYER, a leftover from the delta-based model; the exact path reads the guest's own A/HL/D/E and needs no position. (2) It watched FOUR verdict sites; there are EIGHT. $0720/$0755/$078d/$07c4 are bank 00's movement dispatch (each the instruction after a 'call Z, checkObjectTileCollisions'); $44a0 and $550f are the NPC callers in BANK 03 (bank-qualified, because those addresses exist in every bank); and $18f3 and $1905 belong to checkProjectileTileCollisions. (3) It assumed the next verdict after a call belonged to the same object, which is false across objects — see issue #46. THE PROJECTILE FINDING: checkObjectTileCollisions ($18c0) calls checkTileCollision exactly ONCE, at $18d9, then returns. The other two call sites, $18f0 and $1902, are inside checkProjectileTileCollisions ($18dd) — 'used for enemy projectiles, player attacks, and spells' per the disassembly's own header comment. So the 152 calls a run that read as an unevidenced 'mode 0' are not a movement mode at all; they are projectile tests, and they reach mode 0 legitimately because the $18f6 branch (taken when (flags & $f0) == $40) skips the 'and A,$07 / jr Z, noCollision' guard the sibling path applies at $18e6. MEASURED, both classes: fixtures via check-collision.sh give mode 0 152/152 and mode 1 342/342 verified of seen, 0 dropped; an 8000-frame dx.state explore gives mode 1 2537/2537, mode 2 8/8, mode 3 18/18, 0 dropped. Zero disagreements anywhere, and every call the game made is now either verified or reported as unpaired rather than silently absent.

## What would falsify it

modes 4, 5, 6 and 7 are still NOT REACHED by any run and remain transcribed against no evidence — mode 5 is water, which a land player cannot enter. This claim covers 0/1/2/3 only. It would be falsified if a run reports a nonzero 'CALLED BUT NEVER VERIFIED' or 'DROPPED' count, which would mean a ninth consumer site exists or the object-identity pairing has broken; both are printed on every run for exactly that reason. Note 'mode 0 verified' means the rule's pass-everything branch matched the game on 152 projectile calls — it does NOT mean mode 0 is named as a movement mode, because it is not one.

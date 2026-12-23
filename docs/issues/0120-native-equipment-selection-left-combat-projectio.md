---
id: 120
title: Native equipment selection left combat projections stale
status: resolved
symptom: Selecting owned equipment in the native menu always treats it as a weapon, while AP, DP, attack elements, and player elemental resistance remain cached from startup.
tags: love,equipment,menu,combat,resistance,S010,S016
created: 2026-08-30
updated: 2026-10-04
---

## Root cause

FfaNativeMenu delegates every equipment entry to equip_weapon, FfaInventory does not validate the selected equipment category, and FfaPlayerCombatInputs.refresh_state reuses the startup weapon record instead of deriving all combat projections from the authoritative equipped IDs and decoded definitions. The session also hardcodes elemental resistance to zero.

## Evidence target

Route equipment selection by its decoded category, derive weapon AP/elements/bonuses, helm/armor DP, and FFA armor-only elemental resistance from one combat projection owner, refresh that projection after selection and load/stat changes, and verify projectile resistance changes through the production session.

### Resolution (2026-08-30)
FfaInventory now routes equipped records by decoded category and rejects category-corrupt snapshots.
FfaPlayerCombatInputs derives AP, DP, attack masks, and the source armor-only resistance mask from
authoritative equipped IDs; the menu invokes that projection after selection,
initialization/load/stat paths share it, and the native schema no longer persists derived player defense.
Focused tests and 93 production-session checks pass, including Silver armor reducing projectile
power 12 to 9 through the shipping damage path.

## LÖVE product status (2026-09-30)

`love/game/player_combat.lua` derives the projection and rejects a corrupt loadout, but no focused selftest covers Silver armor resistance or the post-selection refresh — issue 0151.

The retired implementation went with the archived tree; the analysis above is kept because it describes FFA, not that host. `scripts/verify.py` (which runs `tools/check_structure.py`) is the gate over this entry, and `tools/re_frontier.py` is the gate over `docs/re-frontier.md`. This note previously cited two shared-harness tools by a repository-relative path; neither exists in this repository, so the citation named a gate that was never run here.

## Resolution (2026-10-04)

The re-projection already existed and was already wired: `PlayerCombat.refresh_from_inventory`, invoked
by `NativeMenu:_select` through the injected `equipment_changed`. The guest's ordering confirms that is
the right seam — `jp_02_5877` at `$5877` stores the new menu function, then `call calulateAPDP` at
`$587d`. `calulateAPDP` is `02:$57d6-$57fd`: `getTotalAP` from `getEquippedWeaponAP $5b9d`
(equipment offset `$0c` = `power`) plus `wStatPower`, and `wTotalDP` from `wEquippedHelmetDefense` plus
`wEquippedArmorDefense` plus `wStatStamina`. `getEquippedElementalResistances` at `00:$3dd3` ORs the
armor's offset-`$0c` field with a duplicate read of the same field, so it is armor-only, and bank09
`$4428-$4430` reduces a resisted projectile by `power - (power >> 2)`.

**A real defect was found while verifying that:** `refresh_from_inventory` committed `combat[field]`
*inside* the validation loop, so a loadout rejected on a later slot had already overwritten the earlier
ones — a partially applied loadout. Fixed to validate all four fields, then commit.

That reordering is correct but **not separately observable through a test**, because `pairs()` iteration
order makes the partial commit non-deterministic. The selftest therefore pins the observable contract
instead: a refused loadout leaves every projection untouched. Stated here rather than claimed as a
mutation the suite catches, because it does not.

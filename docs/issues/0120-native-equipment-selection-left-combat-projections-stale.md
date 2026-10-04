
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

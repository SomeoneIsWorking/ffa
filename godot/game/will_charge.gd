class_name FfaWillCharge
extends RefCounted

## FFA's special-attack gauge state from wWillCharge and wWillChargeSubPoint.
##
## `tick` models only the playerHousekeeping accumulation branch. The caller owns the
## main-game-state gate and supplies the decoded player Will stat; no player-stat default is
## invented here.
const CHARGE_ADDRESS: int = 0xD858
const SUBPOINT_ADDRESS: int = 0xD880
const MAX_CHARGE: int = 0x40
const SUBPOINT_THRESHOLD: int = 0x96

var charge: int
var subpoint: int

func _init(initial_charge: int = 0, initial_subpoint: int = 0) -> void:
	charge = initial_charge if _is_u8(initial_charge) and initial_charge <= MAX_CHARGE else 0
	subpoint = initial_subpoint if _is_u8(initial_subpoint) else 0

## Add one already-decoded Will value exactly as playerHousekeeping does at bank00:$1d1b.
## The Game Boy addition wraps to eight bits before the threshold comparison.
func tick(stat_will: int) -> Dictionary:
	if not _is_u8(stat_will):
		return {"ok": false, "error": "stat_will must be an unsigned 8-bit value"}
	subpoint = (subpoint + stat_will) & 0xFF
	var increased := false
	if subpoint >= SUBPOINT_THRESHOLD:
		subpoint -= SUBPOINT_THRESHOLD
		charge = mini(charge + 1, MAX_CHARGE)
		increased = true
	return {"ok": true, "charge_increased": increased, "charge": charge, "subpoint": subpoint}

## Mirrors useWillCharge at bank00:$3ed0: return the current gauge and clear it atomically.
func consume() -> int:
	var consumed := charge
	charge = 0
	return consumed

## Mirrors setWillBarMax at bank00:$3e97 without changing the separate accumulation subpoint.
func fill() -> Dictionary:
	var previous := charge
	charge = MAX_CHARGE
	return {"ok": true, "previous": previous, "charge": charge}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

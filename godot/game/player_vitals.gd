class_name FfaPlayerVitals
extends RefCounted

## Player HP is stored independently from movement in FFA's WRAM status block.  This owner keeps
## those two little-endian values and the proven saturating subtraction; callers own initialization,
## damage calculation and death-state policy. Player status deltas are resolved by player_status.gd
## and applied through this owner by player_status_runtime.gd.
const CURRENT_HP_ADDRESS: int = 0xD7B2
const MAX_HP_ADDRESS: int = 0xD7B4

var current_hp: int:
	get:
		return _current_hp

var max_hp: int:
	get:
		return _max_hp

var _current_hp: int = 0
var _max_hp: int = 0
var _validation_error: String = ""

func _init(initial_current_hp: int = 0, initial_max_hp: int = 0) -> void:
	if not _is_u16(initial_current_hp) or not _is_u16(initial_max_hp):
		_validation_error = "player HP values must be unsigned 16-bit values"
		return
	_current_hp = initial_current_hp
	_max_hp = initial_max_hp

func set_current_hp(value: int) -> bool:
	if not _is_u16(value):
		_validation_error = "current_hp must be an unsigned 16-bit value"
		return false
	_current_hp = value
	return true

func set_max_hp(value: int) -> bool:
	if not _is_u16(value):
		_validation_error = "max_hp must be an unsigned 16-bit value"
		return false
	_max_hp = value
	return true

func fill_to_max(value: int) -> bool:
	if not _is_u16(value):
		_validation_error = "full HP value must be an unsigned 16-bit value"
		return false
	_max_hp = value
	_current_hp = value
	return true

## Adds a decoded item effect to HP and clamps to the FFA max-HP field.
func restore_health(amount: int) -> Dictionary:
	if not _is_u16(amount):
		_validation_error = "restore amount must be an unsigned 16-bit value"
		return {"ok": false, "error": _validation_error}
	var previous_hp := _current_hp
	_current_hp = mini(_current_hp + amount, _max_hp)
	return {"ok": true, "amount": amount, "restored": _current_hp - previous_hp,
		"remaining_hp": _current_hp}

## Mirrors subHP at bank00:$3e25. The caller supplies already-decoded damage.
func subtract_damage(damage: int) -> Dictionary:
	if not _is_u16(damage):
		_validation_error = "damage must be an unsigned 16-bit value"
		return {"ok": false, "error": _validation_error}
	_current_hp = maxi(_current_hp - damage, 0)
	return {"ok": true, "damage": damage, "remaining_hp": _current_hp, "defeated": _current_hp == 0}

func is_defeated() -> bool:
	return _current_hp == 0

func validation_error() -> String:
	return _validation_error

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF

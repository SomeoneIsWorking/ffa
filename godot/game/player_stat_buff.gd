class_name FfaPlayerStatBuff
extends RefCounted

## FFA's one-active-item stat backup and timer from bank02:$7084 and bank00:$1d3a.
##
## The item record's offset-$b/$c nibbles map in order to Stamina, Power, Wisdom,
## and Will. The owner mutates the caller's authoritative stats dictionary and keeps
## the transient backup needed to restore it; save policy remains outside this owner.

const STAT_NAMES := ["stamina", "power", "wisdom", "will"]
const BASE_DURATION_TICKS: int = 0x258
const WILL_DURATION_MULTIPLIER: int = 10
const MAX_STAT: int = 0x63
const MAX_WILL_CHARGE: int = 0x40

var active: bool = false
var remaining_ticks: int = 0
var expired_pending: bool = false
var _backup: Dictionary = {}

func apply(stats: Dictionary, element_mask: int, bonus_mask: int, will_charge: int) -> Dictionary:
	var error := _validate_inputs(stats, element_mask, bonus_mask, will_charge)
	if not error.is_empty():
		return _failure(error)
	if active:
		return {"ok": true, "applied": false, "active": true,
			"remaining_ticks": remaining_ticks, "stats": stats.duplicate(true)}
	_backup = stats.duplicate(true)
	var packed_bonuses := [
		(element_mask >> 4) & 0x0F,
		element_mask & 0x0F,
		(bonus_mask >> 4) & 0x0F,
		bonus_mask & 0x0F,
	]
	for index in STAT_NAMES.size():
		var key: String = STAT_NAMES[index]
		stats[key] = mini(int(stats[key]) + int(packed_bonuses[index]), MAX_STAT)
	remaining_ticks = BASE_DURATION_TICKS + will_charge * WILL_DURATION_MULTIPLIER
	active = true
	expired_pending = false
	return {"ok": true, "applied": true, "active": true,
		"remaining_ticks": remaining_ticks, "stats": stats.duplicate(true)}

## Mirrors the global timer pass, which continues while menus or other game states block housekeeping.
func advance() -> Dictionary:
	if not active:
		return {"ok": true, "expired_pending": false, "active": false, "remaining_ticks": 0}
	if expired_pending:
		return {"ok": true, "expired_pending": true, "active": true,
			"remaining_ticks": 0}
	remaining_ticks -= 1
	if remaining_ticks > 0:
		return {"ok": true, "expired_pending": false, "active": true,
			"remaining_ticks": remaining_ticks}
	remaining_ticks = 0
	expired_pending = true
	return {"ok": true, "expired_pending": true, "active": true, "remaining_ticks": 0}

## Player housekeeping consumes the pending expiry only after normal gameplay resumes.
func expire(stats: Dictionary) -> Dictionary:
	if not _valid_stats(stats):
		return _failure("stat-buff expiry requires four bounded player stats")
	if not active or not expired_pending:
		return {"ok": true, "expired": false, "active": active,
			"remaining_ticks": remaining_ticks}
	var cleared := clear(stats)
	if not cleared.ok:
		return cleared
	cleared["expired"] = true
	return cleared

func clear(stats: Dictionary) -> Dictionary:
	if not _valid_stats(stats):
		return _failure("stat-buff clear requires four bounded player stats")
	if not active:
		return {"ok": true, "cleared": false, "active": false,
			"remaining_ticks": 0, "stats": stats.duplicate(true)}
	if not _valid_stats(_backup):
		return _failure("active stat buff has no valid backup")
	for key in STAT_NAMES:
		stats[key] = int(_backup[key])
	active = false
	remaining_ticks = 0
	expired_pending = false
	_backup = {}
	return {"ok": true, "cleared": true, "active": false,
		"remaining_ticks": 0, "stats": stats.duplicate(true)}

## FFA swaps the unsaved backup into the four durable stat bytes while serializing a save.
## Return that durable projection without disturbing the live boosted transaction.
func stats_for_save(stats: Dictionary) -> Dictionary:
	if not _valid_stats(stats):
		return _failure("stat-buff save projection requires four bounded player stats")
	if active:
		if not _valid_stats(_backup):
			return _failure("active stat buff has no valid save backup")
		return {"ok": true, "stats": _backup.duplicate(true)}
	return {"ok": true, "stats": stats.duplicate(true)}

## Successful native loads rebuild transient timer state without rewriting the loaded stats.
func reset() -> void:
	active = false
	remaining_ticks = 0
	expired_pending = false
	_backup = {}

func _validate_inputs(stats: Dictionary, element_mask: int, bonus_mask: int,
		will_charge: int) -> String:
	if not _valid_stats(stats):
		return "stat buff requires four bounded player stats"
	if not _is_u8(element_mask) or not _is_u8(bonus_mask):
		return "stat-buff item fields must be unsigned bytes"
	if will_charge < 0 or will_charge > MAX_WILL_CHARGE:
		return "stat-buff Will charge must be in the range 0..$40"
	return ""

func _valid_stats(stats: Dictionary) -> bool:
	if not stats.has_all(STAT_NAMES):
		return false
	for key in STAT_NAMES:
		var value := int(stats[key])
		if value < 0 or value > MAX_STAT:
			return false
	return true

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

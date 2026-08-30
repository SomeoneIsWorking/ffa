class_name FfaPlayerStatus
extends RefCounted

## Native owner for FFA's player status byte and the bounded status timing path.
##
## The persistent flags and timing constants mirror bank02:$78c6's updateStatusEffects path.
## Cross-owner HP, RNG, defense, and action-gate consequences live in player_status_runtime.gd;
## graphics, music, and menu presentation remain session/presentation concerns.

const POISON: int = 1 << 0
const DARK: int = 1 << 1
const STONE: int = 1 << 2
const MOOGLE: int = 1 << 3
const FUJI_ASK: int = 1 << 4
const CLEARABLE_MASK: int = POISON | DARK | STONE | MOOGLE
const EFFECT_MASK: int = CLEARABLE_MASK | FUJI_ASK
const STATUS_DURATION_FRAMES: int = 0x1E0
const STATUS_TICK_INTERVAL_FRAMES: int = 0x3C

const _TIMED_FLAGS: Array[int] = [POISON, DARK, STONE, MOOGLE, FUJI_ASK]
const _PERIODIC_FLAGS: Array[int] = [POISON, FUJI_ASK]

var flags: int = 0
var validation_error: String = ""
var _duration_remaining: Dictionary = {}
var _tick_remaining: Dictionary = {}

func _init(initial_flags: int = 0) -> void:
	if not _is_u8(initial_flags):
		validation_error = "player status flags must be an unsigned 8-bit value"
		return
	inflict(initial_flags)

func apply(mask: int) -> bool:
	return bool(inflict(mask).ok)

func inflict(mask: int) -> Dictionary:
	if not _is_u8(mask):
		return _failure("status mask must be an unsigned 8-bit value")
	var previous := flags
	flags = (flags | mask) & 0xFF
	for status_flag in _TIMED_FLAGS:
		if (mask & status_flag) == 0:
			continue
		_duration_remaining[status_flag] = STATUS_DURATION_FRAMES
		if status_flag in _PERIODIC_FLAGS:
			_tick_remaining[status_flag] = 1
	return {"ok": true, "flags": flags, "new": mask & (~previous) & 0xFF,
		"refreshed": mask & previous & 0xFF}

func clear(mask: int) -> Dictionary:
	if not _is_u8(mask):
		return _failure("status mask must be an unsigned 8-bit value")
	var removed := flags & mask
	flags &= (~mask) & 0xFF
	for status_flag in _TIMED_FLAGS:
		if (mask & status_flag) != 0:
			_duration_remaining.erase(status_flag)
			_tick_remaining.erase(status_flag)
	return {"ok": true, "mask": mask, "removed": removed, "flags": flags}

func has(mask: int) -> bool:
	return _is_u8(mask) and (flags & mask) == mask

func snapshot() -> Dictionary:
	return {"flags": flags}

## Native loads intentionally restart status timers; FFA SRAM does not store those timers.
func restore(snapshot_data: Dictionary) -> Dictionary:
	if not snapshot_data.has("flags") or not _is_u8(int(snapshot_data.flags)):
		return _failure("status snapshot flags must be an unsigned byte")
	clear(0xFF)
	return inflict(int(snapshot_data.flags))

## Resolve playerHit's second random roll without advancing a random owner.
static func resolve_infliction(status_mask: int, random_byte: int) -> Dictionary:
	if not _is_u8(status_mask) or not _is_u8(random_byte):
		return {"ok": false, "error": "status roll inputs must be unsigned bytes"}
	var swapped := ((random_byte >> 4) | ((random_byte & 0x0F) << 4)) & 0xFF
	var inflicted := swapped & random_byte & status_mask & CLEARABLE_MASK
	return {"ok": true, "status_mask": status_mask, "random_byte": random_byte,
		"inflicted": inflicted}

## Advance one native fixed tick. HP mutation stays in PlayerVitals; this owner returns the
## exact bounded poison/Fuji deltas and expires timed flags after the FFA duration.
func tick(max_hp: int, current_hp: int, main_game_state: int = 0) -> Dictionary:
	if not _is_u16(max_hp) or not _is_u16(current_hp) or current_hp > max_hp:
		return _failure("status tick HP values are outside their bounded range")
	if not _is_u8(main_game_state):
		return _failure("status tick main-game-state must be an unsigned byte")
	var working_hp := current_hp
	var damage := 0
	var healing := 0
	var ticked := 0
	var expired := 0
	for status_flag in _TIMED_FLAGS:
		if (flags & status_flag) == 0:
			continue
		if main_game_state == 0 and working_hp > 0 and status_flag in _PERIODIC_FLAGS:
			var next_tick := int(_tick_remaining.get(status_flag, 1)) - 1
			if next_tick <= 0:
				var amount := (max_hp / 20) + 1
				if status_flag == POISON:
					var poison_damage := mini(working_hp, amount)
					working_hp -= poison_damage
					damage += poison_damage
				else:
					var fuji_healing := mini(max_hp - working_hp, amount)
					working_hp += fuji_healing
					healing += fuji_healing
				ticked |= status_flag
				_tick_remaining[status_flag] = STATUS_TICK_INTERVAL_FRAMES
			else:
				_tick_remaining[status_flag] = next_tick
		var remaining := int(_duration_remaining.get(status_flag, STATUS_DURATION_FRAMES)) - 1
		if remaining <= 0:
			expired |= status_flag
			_duration_remaining.erase(status_flag)
			_tick_remaining.erase(status_flag)
		else:
			_duration_remaining[status_flag] = remaining
	if expired != 0:
		flags &= (~expired) & 0xFF
	return {"ok": true, "damage": damage, "healing": healing, "ticked": ticked,
		"expired": expired, "flags": flags}

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF

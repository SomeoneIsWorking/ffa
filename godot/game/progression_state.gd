class_name FfaProgressionState
extends RefCounted

## Native owner for the generic FFA progression fields.
##
## FFA stores level, saturated 24-bit experience, money, and a 128-bit script-flag
## bank separately from the room runtime. Flag meanings belong to future authored
## events; this owner only preserves the evidenced storage and operations.

const MAX_EXPERIENCE: int = 999999
const MIN_LEVEL: int = 1
const MAX_LEVEL: int = 99
const SCRIPT_FLAG_COUNT: int = 128
const SCRIPT_FLAG_BYTES: int = SCRIPT_FLAG_COUNT / 8

var level: int = 1
var experience: int = 0
var money: int = 0
var script_flags: Array[int] = []
var validation_error: String = ""

func _init(initial_level: int = 1, initial_experience: int = 0, initial_money: int = 0,
		initial_script_flags: Array = []) -> void:
	script_flags.resize(SCRIPT_FLAG_BYTES)
	script_flags.fill(0)
	if initial_level < MIN_LEVEL or initial_level > MAX_LEVEL:
		validation_error = "level must be in FFA's range 1..99"
		return
	if initial_experience < 0 or initial_experience > MAX_EXPERIENCE:
		validation_error = "experience must be in the FFA range 0..999999"
		return
	if not _is_u16(initial_money):
		validation_error = "money must be an unsigned 16-bit value"
		return
	level = initial_level
	experience = initial_experience
	money = initial_money
	if not initial_script_flags.is_empty():
		var flags_result := set_script_flags(initial_script_flags)
		if not flags_result.ok:
			return

func set_level(value: int) -> bool:
	if value < MIN_LEVEL or value > MAX_LEVEL:
		validation_error = "level must be in FFA's range 1..99"
		return false
	level = value
	return true

func set_experience(value: int) -> bool:
	if value < 0 or value > MAX_EXPERIENCE:
		validation_error = "experience must be in the FFA range 0..999999"
		return false
	experience = value
	return true

func add_experience(amount: int) -> Dictionary:
	if amount < 0 or amount > MAX_EXPERIENCE:
		return _failure("experience gain must be in the range 0..999999")
	var previous := experience
	experience = mini(experience + amount, MAX_EXPERIENCE)
	return {"ok": true, "gained": experience - previous, "experience": experience,
		"saturated": experience == MAX_EXPERIENCE}

func set_money(value: int) -> bool:
	if not _is_u16(value):
		validation_error = "money must be an unsigned 16-bit value"
		return false
	money = value
	return true

func add_money(amount: int) -> Dictionary:
	if not _is_u16(amount):
		return _failure("money gain must be an unsigned 16-bit value")
	var previous := money
	money = mini(money + amount, 0xFFFF)
	return {"ok": true, "gained": money - previous, "money": money,
		"saturated": money == 0xFFFF}

func take_money(amount: int) -> Dictionary:
	if not _is_u16(amount):
		return _failure("money cost must be an unsigned 16-bit value")
	if amount > money:
		return {"ok": false, "error": "not enough money", "money": money}
	money -= amount
	return {"ok": true, "spent": amount, "money": money}

func get_script_flag(index: int) -> Dictionary:
	if not _is_flag_index(index):
		return _failure("script flag index must be in the range 0..127")
	var byte_index := index / 8
	var mask := 1 << (index % 8)
	return {"ok": true, "index": index, "set": (script_flags[byte_index] & mask) != 0}

func set_script_flag(index: int, enabled: bool = true) -> Dictionary:
	if not _is_flag_index(index):
		return _failure("script flag index must be in the range 0..127")
	var byte_index := index / 8
	var mask := 1 << (index % 8)
	if enabled:
		script_flags[byte_index] |= mask
	else:
		script_flags[byte_index] &= (~mask) & 0xFF
	return {"ok": true, "index": index, "set": enabled}

func set_script_flags(values: Array) -> Dictionary:
	if values.size() != SCRIPT_FLAG_BYTES:
		return _failure("script flags must contain sixteen bytes")
	var next_flags: Array[int] = []
	for value in values:
		if not _is_u8(int(value)):
			return _failure("script-flag bytes must be unsigned 8-bit values")
		next_flags.append(int(value))
	script_flags = next_flags
	return {"ok": true, "script_flags": script_flags.duplicate()}

func snapshot() -> Dictionary:
	return {"level": level, "experience": experience, "money": money,
		"script_flags": script_flags.duplicate()}

func restore(snapshot_data: Dictionary) -> Dictionary:
	if not snapshot_data.has_all(["level", "experience", "money", "script_flags"]):
		return _failure("progression snapshot is missing a required field")
	var incoming_flags: Array = snapshot_data.script_flags
	var incoming_level := int(snapshot_data.level)
	var incoming_experience := int(snapshot_data.experience)
	var incoming_money := int(snapshot_data.money)
	if incoming_level < MIN_LEVEL or incoming_level > MAX_LEVEL:
		return _failure("level must be in FFA's range 1..99")
	if incoming_experience < 0 or incoming_experience > MAX_EXPERIENCE:
		return _failure("experience must be in the FFA range 0..999999")
	if not _is_u16(incoming_money):
		return _failure("money must be an unsigned 16-bit value")
	var flags_result := set_script_flags(incoming_flags)
	if not flags_result.ok:
		return flags_result
	level = incoming_level
	experience = incoming_experience
	money = incoming_money
	return {"ok": true, "progression": snapshot()}

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF

static func _is_flag_index(value: int) -> bool:
	return value >= 0 and value < SCRIPT_FLAG_COUNT

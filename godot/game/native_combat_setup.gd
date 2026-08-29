class_name FfaNativeCombatSetup
extends RefCounted

## Portable native-session setup. This is authored state, not a save-file decoder: the FFA ROM
## supplies the table and presentation bytes during initialization, while this file supplies the
## native session's explicit starting values without retaining a ROM or requiring AoM/DX data.

const REQUIRED_KEYS := [
	"player_hp", "player_stats", "equipment_id", "main_game_state", "will_charge",
	"will_subpoint", "player_defense", "random_state",
]
const OPTIONAL_KEYS := ["player_mana", "starting_item", "starting_magic", "progression"]

static func load_file(path: String = "res://data/diorama/native-combat.txt") -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("native combat setup is missing: %s" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("native combat setup could not be opened: %s" % path)
	return parse(file.get_as_text())

static func parse(text: String) -> Dictionary:
	var values: Dictionary = {}
	var line_number := 0
	for raw_line in text.split("\n"):
		line_number += 1
		var line := raw_line.split("#", true, 1)[0].strip_edges()
		if line.is_empty():
			continue
		var fields := line.split(" ", false)
		if fields.size() < 2:
			return _failure("native combat setup line %d needs a key and values" % line_number)
		var key: String = fields[0]
		if values.has(key):
			return _failure("native combat setup line %d repeats '%s'" % [line_number, key])
		var parsed: Variant = _parse_line(key, fields.slice(1), line_number)
		if parsed is String:
			return _failure(String(parsed))
		values[key] = parsed

	for key in REQUIRED_KEYS:
		if not values.has(key):
			return _failure("native combat setup is missing '%s'" % key)
	return _validate(values)

static func _parse_line(key: String, fields: Array, line_number: int) -> Variant:
	var expected_count := 1
	if key in ["player_hp", "player_mana", "player_stats", "random_state", "progression"]:
		expected_count = 2 if key in ["player_hp", "player_mana", "random_state"] else 3
	if not key in REQUIRED_KEYS and not key in OPTIONAL_KEYS:
		return "native combat setup line %d has unknown key '%s'" % [line_number, key]
	if fields.size() != expected_count:
		return "native combat setup line %d key '%s' needs %d values" % [line_number, key, expected_count]
	var parsed: Array[int] = []
	for field in fields:
		if not String(field).is_valid_int():
			return "native combat setup line %d key '%s' has non-integer value '%s'" % [line_number, key, field]
		parsed.append(String(field).to_int())
	return parsed[0] if expected_count == 1 else parsed

static func _validate(values: Dictionary) -> Dictionary:
	var hp: Array = values.player_hp
	var mana: Array = values.get("player_mana", [0, 0])
	var stats: Array = values.player_stats
	var random_state: Array = values.random_state
	var progression: Array = values.get("progression", [1, 0, 0])
	if not _u16(int(hp[0])) or not _u16(int(hp[1])):
		return _failure("player_hp values must be unsigned 16-bit values")
	if int(hp[0]) > int(hp[1]):
		return _failure("player current HP cannot exceed max HP")
	if not _u16(int(mana[0])) or not _u16(int(mana[1])):
		return _failure("player_mana values must be unsigned 16-bit values")
	if int(mana[0]) > int(mana[1]):
		return _failure("player current mana cannot exceed max mana")
	if not _u8(int(progression[0])) or int(progression[1]) < 0 or \
			int(progression[1]) > 999999 or not _u16(int(progression[2])):
		return _failure("progression values are outside their bounded native ranges")
	for value in stats:
		if not _u8(int(value)):
			return _failure("player_stats values must be unsigned 8-bit values")
	if int(values["equipment_id"]) < 1 or int(values["equipment_id"]) > 46:
		return _failure("equipment_id must be in the FFA one-based range 1..46")
	for key in ["main_game_state", "will_charge", "will_subpoint"]:
		if not _u8(int(values[key])):
			return _failure("%s must be an unsigned 8-bit value" % key)
	if not _u8(int(values["player_defense"])):
		return _failure("player_defense must be an unsigned 8-bit value")
	var starting_item := int(values.get("starting_item", 0))
	if starting_item != 0 and (starting_item < 9 or starting_item > 65):
		return _failure("starting_item must be 0 or in the FFA unified item range 9..65")
	var starting_magic := int(values.get("starting_magic", 0))
	if starting_magic != 0 and (starting_magic < 1 or starting_magic > 8):
		return _failure("starting_magic must be 0 or in the FFA spell range 1..8")
	if int(values["will_charge"]) > 0x40:
		return _failure("will_charge must be in the FFA range 0..$40")
	for value in random_state:
		if not _u8(int(value)):
			return _failure("random_state values must be unsigned 8-bit values")
	return {
		"ok": true,
		"player_current_hp": int(hp[0]),
		"player_max_hp": int(hp[1]),
		"player_current_mana": int(mana[0]),
		"player_max_mana": int(mana[1]),
		"stat_stamina": int(stats[0]),
		"stat_power": int(stats[1]),
		"stat_will": int(stats[2]),
		"equipment_id": int(values["equipment_id"]),
		"main_game_state": int(values["main_game_state"]),
		"will_charge": int(values["will_charge"]),
		"will_subpoint": int(values["will_subpoint"]),
		"player_defense": int(values["player_defense"]),
		"starting_item": starting_item,
		"starting_magic": starting_magic,
		"random_state0": int(random_state[0]),
		"random_state1": int(random_state[1]),
		"progression_level": int(progression[0]),
		"progression_experience": int(progression[1]),
		"progression_money": int(progression[2]),
	}

static func _u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

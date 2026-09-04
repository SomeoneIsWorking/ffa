class_name FfaNativeScriptEvents
extends RefCounted

const FlagConditions = preload("res://godot/game/script_flag_conditions.gd")

## Native owner for the generic reward/flag operations used by FFA script opcodes.
##
## This is an effect boundary, not a room-script interpreter. It preserves the observed
## operand conventions (item/magic/equipment table indexes are incremented by the ROM) while
## leaving trigger locations and individual flag meanings to authored event data.

var _progression: RefCounted
var _inventory: RefCounted
var _music_request: Callable
var validation_error: String = ""

func _init(progression: RefCounted, inventory: RefCounted,
		music_request: Callable = Callable()) -> void:
	_progression = progression
	_inventory = inventory
	_music_request = music_request

func execute(command: Dictionary) -> Dictionary:
	if _progression == null or _inventory == null:
		return _failure("script effects require progression and inventory owners")
	var operation := String(command.get("op", ""))
	match operation:
		"if_flags":
			return _if_flags(command.get("conditions", []))
		"set_flag":
			return _set_flag(command.get("index", -1), true)
		"clear_flag":
			return _set_flag(command.get("index", -1), false)
		"set_rng_bits":
			return _set_rng_bits(command.get("value", -1))
		"set_music":
			return _set_music(command.get("request", -1))
		"give_xp":
			return _progression.add_experience(int(command.get("amount", -1)))
		"give_money":
			return _progression.add_money(int(command.get("amount", -1)))
		"take_money":
			return _take_money(command.get("amount", -1))
		"give_item":
			return _give_table_entry(command.get("table_index", -1), "item")
		"remove_item":
			return _remove_table_entry(command.get("table_index", -1), "item")
		"give_magic":
			return _give_table_entry(command.get("table_index", -1), "magic")
		"remove_magic":
			return _remove_table_entry(command.get("table_index", -1), "magic")
		"give_equipment":
			return _give_table_entry(command.get("table_index", -1), "equipment")
		"remove_equipment":
			return _remove_table_entry(command.get("table_index", -1), "equipment")
		_:
			return _failure("script operation '%s' is not ported" % operation)

func _take_money(raw_amount: Variant) -> Dictionary:
	if typeof(raw_amount) != TYPE_INT or int(raw_amount) < 0 or int(raw_amount) > 0xFFFF:
		return _failure("money cost must be an unsigned 16-bit value")
	var result: Dictionary = _progression.take_money(int(raw_amount))
	if result.ok:
		var cleared: Dictionary = _progression.set_script_flag(6, false)
		if not cleared.ok:
			return cleared
		result["insufficient_money"] = false
		result["flag_index"] = 6
		return result
	if result.get("error", "") != "not enough money":
		return result
	var flagged: Dictionary = _progression.set_script_flag(6, true)
	if not flagged.ok:
		return flagged
	return {"ok": true, "spent": 0, "money": _progression.money,
		"insufficient_money": true, "flag_index": 6}

func _if_flags(raw_conditions: Variant) -> Dictionary:
	return FlagConditions.matches(_progression, raw_conditions, true)

func _set_flag(raw_index: Variant, enabled: bool) -> Dictionary:
	if typeof(raw_index) != TYPE_INT or int(raw_index) < 0 or int(raw_index) > 0x7F:
		return _failure("script flag index must be an unsigned 7-bit value")
	return _progression.set_script_flag(int(raw_index), enabled)

## sRNG overwrites bits 6 and 7 of wScriptFlags0F with a two-bit random value.
func _set_rng_bits(raw_value: Variant) -> Dictionary:
	if typeof(raw_value) != TYPE_INT or int(raw_value) < 0 or int(raw_value) > 3:
		return _failure("script RNG value must be in the range 0..3")
	var value := int(raw_value)
	var low: Dictionary = _progression.set_script_flag(126, (value & 0x01) != 0)
	if not low.ok:
		return low
	var high: Dictionary = _progression.set_script_flag(127, (value & 0x02) != 0)
	if not high.ok:
		return high
	return {"ok": true, "value": value, "flag_indices": [126, 127]}

func _set_music(raw_request: Variant) -> Dictionary:
	if typeof(raw_request) != TYPE_INT or int(raw_request) < 0 or int(raw_request) > 0xff:
		return _failure("music request must be an unsigned byte")
	if not _music_request.is_valid():
		return _failure("script music effect requires the native audio request boundary")
	var result: Variant = _music_request.call(int(raw_request))
	if not result is Dictionary:
		return _failure("native audio request boundary returned no result")
	if not bool(result.get("ok", false)):
		return _failure(String(result.get("error", "native audio request failed")))
	result["music_request"] = int(raw_request)
	return result

func _give_table_entry(raw_index: Variant, kind: String) -> Dictionary:
	if typeof(raw_index) != TYPE_INT or int(raw_index) < 0 or int(raw_index) > 0xFF:
		return _failure("%s table index must be an unsigned byte" % kind)
	var index := int(raw_index)
	var result: Dictionary
	match kind:
		"item":
			result = _inventory.give_item(9 + index)
		"magic":
			result = _inventory.give_magic(1 + index)
		"equipment":
			result = _inventory.give_equipment(1 + index)
		_:
			return _failure("unknown script reward kind '%s'" % kind)
	if not result.ok:
		return result
	var capacity_flag: Dictionary = _progression.set_script_flag(5, not bool(result.added))
	if not capacity_flag.ok:
		return capacity_flag
	result["table_index"] = index
	result["kind"] = kind
	result["capacity_flag"] = 5
	return result

func _remove_table_entry(raw_index: Variant, kind: String) -> Dictionary:
	if typeof(raw_index) != TYPE_INT or int(raw_index) < 0 or int(raw_index) > 0xFF:
		return _failure("%s table index must be an unsigned byte" % kind)
	var index := int(raw_index)
	var removed := false
	match kind:
		"item":
			removed = _inventory.remove_item(9 + index)
		"magic":
			removed = _inventory.remove_magic(1 + index)
		"equipment":
			removed = _inventory.remove_equipment(1 + index)
		_:
			return _failure("unknown script reward kind '%s'" % kind)
	return {"ok": true, "removed": removed, "table_index": index, "kind": kind}

func _failure(message: String) -> Dictionary:
	validation_error = message
	return {"ok": false, "error": message}

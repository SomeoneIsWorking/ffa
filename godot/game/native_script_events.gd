class_name FfaNativeScriptEvents
extends RefCounted

## Native owner for the generic reward/flag operations used by FFA script opcodes.
##
## This is an effect boundary, not a room-script interpreter. It preserves the observed
## operand conventions (item/magic/equipment table indexes are incremented by the ROM) while
## leaving trigger locations and individual flag meanings to authored event data.

var _progression: RefCounted
var _inventory: RefCounted
var validation_error: String = ""

func _init(progression: RefCounted, inventory: RefCounted) -> void:
	_progression = progression
	_inventory = inventory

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
	if not raw_conditions is Array:
		return _failure("IfFlags conditions must be an array")
	var conditions: Array = raw_conditions
	if conditions.is_empty():
		return _failure("IfFlags requires at least one condition")
	for raw_condition in conditions:
		if typeof(raw_condition) != TYPE_INT or int(raw_condition) < 0 or int(raw_condition) > 0xFF:
			return _failure("IfFlags conditions must be unsigned bytes")
		var encoded := int(raw_condition)
		var flag_result: Dictionary = _progression.get_script_flag(encoded & 0x7F)
		if not flag_result.ok:
			return flag_result
		var requires_set := (encoded & 0x80) != 0
		if bool(flag_result.set) != requires_set:
			return {"ok": true, "matched": false, "condition": encoded}
	return {"ok": true, "matched": true}

func _set_flag(raw_index: Variant, enabled: bool) -> Dictionary:
	if typeof(raw_index) != TYPE_INT or int(raw_index) < 0 or int(raw_index) > 0x7F:
		return _failure("script flag index must be an unsigned 7-bit value")
	return _progression.set_script_flag(int(raw_index), enabled)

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

class_name FfaNpcChestScriptDecoder
extends RefCounted

const ScriptPointers = preload("res://godot/assets/ffa_script_pointers.gd")

## Decodes the bounded FFA NPC death-chest script family into a private source-identified bundle.
##
## `processNpcDeath` copies one SCRIPT_IDX target into a dynamic chest buffer. The three chest
## NPC records subsequently enter this same program family through `runScriptByIndex`. This
## decoder preserves its real control flow and operands; it deliberately rejects any opcode
## outside the family rather than treating unrecognised bytes as a reward or a no-op.

const OPCODE_END := 0x00
const OPCODE_ELSE := 0x01
const OPCODE_CALL := 0x02
const OPCODE_MESSAGE := 0x04
const OPCODE_IF_FLAG := 0x08
const OPCODE_CHANGE_INTO_EMPTY_CHEST := 0xAF
const OPCODE_RANDOM := 0xC7
const OPCODE_GIVE_ITEM := 0xD4
const OPCODE_GIVE_EQUIPMENT := 0xD8
const OPCODE_SET_FLAG := 0xDA
const OPCODE_SOUND_EFFECT := 0xF9

static func decode(rom: PackedByteArray, raw_script_indices: Variant) -> Dictionary:
	var indices := _normalize_indices(raw_script_indices)
	if not indices.ok:
		return indices
	var root_sources: Dictionary = {}
	for script_index in indices.script_indices:
		var source := ScriptPointers.source_for_index(rom, script_index)
		if not source.ok:
			return _failure("death-chest script %04x: %s" % [script_index, source.error])
		var offset := int(source.rom_offset)
		if root_sources.has(offset):
			return _failure("death-chest scripts %04x and %04x share source byte $%x" %
				[script_index, int(root_sources[offset].script_index), offset])
		root_sources[offset] = source
	var programs: Dictionary = {}
	for script_index in indices.script_indices:
		var source: Dictionary = root_sources[int(ScriptPointers.source_for_index(rom, script_index).rom_offset)]
		var decoded := _decode_program(rom, script_index, source, root_sources)
		if not decoded.ok:
			return decoded
		programs[script_index] = decoded.program
	var result := {"ok": true, "script_indices": indices.script_indices, "programs": programs,
		"script_pointer_source": {"bank": ScriptPointers.POINTER_BANK,
			"cpu_address": ScriptPointers.POINTER_CPU_ADDRESS,
			"rom_offset": ScriptPointers.POINTER_FILE_OFFSET}}
	var validation_error := validate(result)
	if not validation_error.is_empty():
		return _failure("decoded death-chest programs are invalid: %s" % validation_error)
	return result

static func validate(decoded: Variant) -> String:
	if not decoded is Dictionary:
		return "death-chest program data is missing"
	var indices_result := _normalize_indices(decoded.get("script_indices", []))
	if not indices_result.ok:
		return String(indices_result.error)
	var programs: Variant = decoded.get("programs", {})
	if not programs is Dictionary or programs.size() != indices_result.script_indices.size():
		return "death-chest program set does not match its source index set"
	for script_index in indices_result.script_indices:
		if not programs.has(script_index) or not programs[script_index] is Dictionary:
			return "death-chest program %04x is missing" % script_index
		var program: Dictionary = programs[script_index]
		var source: Variant = program.get("source", {})
		var instructions: Variant = program.get("instructions", [])
		if not source is Dictionary or not source.has_all(["bank", "cpu_address", "rom_offset"]) or \
				not instructions is Array or instructions.is_empty():
			return "death-chest program %04x is malformed" % script_index
		if String((instructions as Array).back().get("op", "")) != "end":
			return "death-chest program %04x does not terminate" % script_index
		for instruction_index in instructions.size():
			var instruction: Variant = instructions[instruction_index]
			if not instruction is Dictionary or not instruction.has("op"):
				return "death-chest program %04x instruction %d is malformed" % [script_index, instruction_index]
			var op := String(instruction.op)
			if op == "if_flags" or op == "else":
				var target := int(instruction.get("target", -1))
				if target < 0 or target >= instructions.size():
					return "death-chest program %04x instruction %d has an invalid branch" % [script_index, instruction_index]
			if op == "call" and not programs.has(int(instruction.get("target_script_index", -1))):
				return "death-chest program %04x instruction %d calls outside the family" % [script_index, instruction_index]
	return ""

static func _decode_program(rom: PackedByteArray, script_index: int, source: Dictionary,
		root_sources: Dictionary) -> Dictionary:
	var cursor := int(source.rom_offset)
	var instructions: Array = []
	var instruction_index_by_offset: Dictionary = {}
	var end_offset := -1
	while true:
		if cursor < 0 or cursor >= rom.size():
			return _failure("death-chest script %04x reaches outside the ROM" % script_index)
		if instruction_index_by_offset.has(cursor):
			return _failure("death-chest script %04x loops while decoding at $%x" % [script_index, cursor])
		var source_offset := cursor
		instruction_index_by_offset[source_offset] = instructions.size()
		var opcode := int(rom[cursor])
		cursor += 1
		var instruction := {"source": ScriptPointers.source_for_file_offset(source_offset)}
		match opcode:
			OPCODE_END:
				instruction["op"] = "end"
				instructions.append(instruction)
				end_offset = cursor
				break
			OPCODE_ELSE:
				var else_operand := _byte_at(rom, cursor, script_index, "sELSE branch")
				if not else_operand.ok:
					return else_operand
				cursor += 1
				instruction.merge({"op": "else", "target_offset": cursor + int(else_operand.value)})
			OPCODE_CALL:
				var call_high := _byte_at(rom, cursor, script_index, "sCALL high byte")
				var call_low := _byte_at(rom, cursor + 1, script_index, "sCALL low byte")
				if not call_high.ok:
					return call_high
				if not call_low.ok:
					return call_low
				cursor += 2
				var call_source := ScriptPointers.source_for_call_operands(int(call_high.value),
					int(call_low.value), rom.size())
				if not call_source.ok:
					return _failure("death-chest script %04x: %s" % [script_index, call_source.error])
				var call_offset := int(call_source.rom_offset)
				if not root_sources.has(call_offset):
					return _failure("death-chest script %04x calls byte $%x outside the decoded chest family" %
						[script_index, call_offset])
				instruction.merge({"op": "call", "target_script_index": int(root_sources[call_offset].script_index),
					"target_source": call_source})
			OPCODE_MESSAGE:
				var terminator := _find_message_end(rom, cursor)
				if terminator < 0:
					return _failure("death-chest script %04x message exceeds the ROM" % script_index)
				instruction.merge({"op": "message", "bytes": rom.slice(cursor, terminator),
					"text_source": ScriptPointers.source_for_file_offset(cursor)})
				cursor = terminator + 1
			OPCODE_IF_FLAG:
				var conditions := PackedByteArray()
				while true:
					var condition := _byte_at(rom, cursor, script_index, "sIF_FLAG conditions")
					if not condition.ok:
						return condition
					cursor += 1
					if int(condition.value) == OPCODE_END:
						break
					conditions.append(int(condition.value))
				var branch := _byte_at(rom, cursor, script_index, "sIF_FLAG branch")
				if not branch.ok:
					return branch
				cursor += 1
				instruction.merge({"op": "if_flags", "conditions": conditions,
					"target_offset": cursor + int(branch.value)})
			OPCODE_CHANGE_INTO_EMPTY_CHEST:
				instruction["op"] = "change_into_empty_chest"
			OPCODE_RANDOM:
				instruction["op"] = "random"
			OPCODE_GIVE_ITEM, OPCODE_GIVE_EQUIPMENT, OPCODE_SET_FLAG, OPCODE_SOUND_EFFECT:
				var operand := _byte_at(rom, cursor, script_index, "script operand")
				if not operand.ok:
					return operand
				cursor += 1
				var op := "give_item" if opcode == OPCODE_GIVE_ITEM else \
					("give_equipment" if opcode == OPCODE_GIVE_EQUIPMENT else \
					("set_flag" if opcode == OPCODE_SET_FLAG else "sound_effect"))
				instruction.merge({"op": op, "operand": int(operand.value)})
			_:
				return _failure("death-chest script %04x uses unported opcode $%02x at $%x" %
					[script_index, opcode, source_offset])
		instructions.append(instruction)
	for instruction in instructions:
		var op := String(instruction.op)
		if op != "if_flags" and op != "else":
			continue
		var target_offset := int(instruction.target_offset)
		if target_offset == end_offset:
			instruction["target"] = instructions.size() - 1
		elif instruction_index_by_offset.has(target_offset):
			instruction["target"] = int(instruction_index_by_offset[target_offset])
		else:
			return _failure("death-chest script %04x branch reaches non-instruction byte $%x" %
				[script_index, target_offset])
		instruction.erase("target_offset")
	return {"ok": true, "program": {"script_index": script_index, "source": source.duplicate(true),
		"instructions": instructions}}

static func _normalize_indices(raw_indices: Variant) -> Dictionary:
	if not raw_indices is Array:
		return _failure("death-chest script indices must be an array")
	var unique: Dictionary = {}
	for raw_index in raw_indices:
		if typeof(raw_index) != TYPE_INT or int(raw_index) < 1 or \
				int(raw_index) >= ScriptPointers.POINTER_COUNT:
			return _failure("death-chest script indexes must be in 1..%d" % [ScriptPointers.POINTER_COUNT - 1])
		unique[int(raw_index)] = true
	var script_indices: Array[int] = []
	for script_index in unique:
		script_indices.append(int(script_index))
	script_indices.sort()
	return {"ok": true, "script_indices": script_indices}

static func _byte_at(rom: PackedByteArray, offset: int, script_index: int, label: String) -> Dictionary:
	if offset < 0 or offset >= rom.size():
		return _failure("death-chest script %04x %s exceeds the ROM" % [script_index, label])
	return {"ok": true, "value": int(rom[offset])}

static func _find_message_end(rom: PackedByteArray, start: int) -> int:
	for offset in range(start, rom.size()):
		if int(rom[offset]) == OPCODE_END:
			return offset
	return -1

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

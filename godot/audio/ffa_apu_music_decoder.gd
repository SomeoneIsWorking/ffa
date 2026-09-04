class_name FfaApuMusicDecoder
extends RefCounted

## Decodes FFA's bank-$0f music bytecode into compact, address-free control-flow graphs.
##
## Requests are one-based and select channel-2/channel-1/channel-3 entry points. Every source
## pointer becomes an instruction index or a validated envelope/wave resource ID; the private
## bundle retains neither guest addresses nor a raw slice of the ROM.

const ROM_BANK := 0x0f
const BANK_ADDRESS_BEGIN := 0x4000
const BANK_ADDRESS_END := 0x8000
const SONG_TABLE_ADDRESS := 0x4a12
const NOTE_FREQUENCY_TABLE_ADDRESS := 0x41a0
const NOTE_FREQUENCY_COUNT := 85
const NOTE_DURATION_TABLE_ADDRESS := 0x424a
const NOTE_DURATION_COUNT := 13
const REQUEST_COUNT := 30
const MAX_GRAPH_INSTRUCTIONS := 16384
const MAX_ENVELOPE_EVENTS := 512

const TRACK_SPECS := [
	{"name": "channel_2", "table_offset": 0, "kind": 2},
	{"name": "channel_1", "table_offset": 2, "kind": 1},
	{"name": "channel_3", "table_offset": 4, "kind": 3},
]

static func decode(rom: PackedByteArray) -> Dictionary:
	var minimum_size := _rom_offset(BANK_ADDRESS_END - 1) + 1
	if rom.size() < minimum_size:
		return _failure("music decoder needs %d ROM bytes; got %d" % [minimum_size, rom.size()])
	var frequencies := PackedInt32Array()
	for index in NOTE_FREQUENCY_COUNT:
		frequencies.append(_read_word(rom, NOTE_FREQUENCY_TABLE_ADDRESS + index * 2))
	var durations := PackedByteArray()
	for index in NOTE_DURATION_COUNT:
		durations.append(_read_byte(rom, NOTE_DURATION_TABLE_ADDRESS + index))
	var context := {
		"volume_envelopes": [], "volume_envelope_ids": {},
		"vibrato_envelopes": [], "vibrato_envelope_ids": {},
		"wave_patterns": [], "wave_pattern_ids": {},
	}
	var tracks: Dictionary = {}
	for spec in TRACK_SPECS:
		var entry_addresses: Array[int] = []
		for request_index in REQUEST_COUNT:
			entry_addresses.append(_read_word(rom,
				SONG_TABLE_ADDRESS + request_index * 6 + int(spec.table_offset)))
		var graph := _decode_track_graph(rom, entry_addresses, int(spec.kind), durations, context)
		if not graph.ok:
			return _failure("%s %s" % [spec.name, graph.error])
		tracks[spec.name] = graph
	var decoded := {
		"ok": true,
		"request_count": REQUEST_COUNT,
		"note_frequencies": frequencies,
		"tracks": tracks,
		"volume_envelopes": context.volume_envelopes,
		"vibrato_envelopes": context.vibrato_envelopes,
		"wave_patterns": context.wave_patterns,
	}
	var validation_error := validate(decoded)
	if not validation_error.is_empty():
		return _failure(validation_error)
	return decoded

static func validate(decoded: Dictionary) -> String:
	if not decoded.get("ok", false) or int(decoded.get("request_count", -1)) != REQUEST_COUNT:
		return "music request denominator is not %d" % REQUEST_COUNT
	var frequencies: Variant = decoded.get("note_frequencies", PackedInt32Array())
	if not frequencies is PackedInt32Array or frequencies.size() != NOTE_FREQUENCY_COUNT:
		return "music frequency table is not %d entries" % NOTE_FREQUENCY_COUNT
	var tracks: Variant = decoded.get("tracks", {})
	if not tracks is Dictionary or tracks.size() != TRACK_SPECS.size():
		return "music track set is not three channels"
	var resource_error := _validate_resources(decoded)
	if not resource_error.is_empty():
		return resource_error
	for spec in TRACK_SPECS:
		var track_error := _validate_track(tracks.get(spec.name, {}), String(spec.name), decoded)
		if not track_error.is_empty():
			return track_error
	return ""

static func _decode_track_graph(rom: PackedByteArray, entry_addresses: Array[int], channel_kind: int,
		durations: PackedByteArray, context: Dictionary) -> Dictionary:
	var pending: Array[int] = entry_addresses.duplicate()
	var nodes: Dictionary = {}
	while not pending.is_empty():
		if nodes.size() >= MAX_GRAPH_INSTRUCTIONS:
			return _failure("exceeded %d reachable instructions" % MAX_GRAPH_INSTRUCTIONS)
		var address: int = pending.pop_front()
		if nodes.has(address):
			continue
		var parsed := _parse_instruction(rom, address, channel_kind, durations, context)
		if not parsed.ok:
			return parsed
		parsed.erase("ok")
		nodes[address] = parsed
		for edge_key in ["_next", "_target"]:
			if parsed.has(edge_key):
				pending.append(int(parsed[edge_key]))
	var addresses: Array = nodes.keys()
	addresses.sort()
	var instruction_ids: Dictionary = {}
	for index in addresses.size():
		instruction_ids[int(addresses[index])] = index
	var instructions: Array[Dictionary] = []
	for address_value in addresses:
		var instruction: Dictionary = nodes[address_value].duplicate(true)
		for mapping in [["_next", "next"], ["_target", "target"]]:
			if instruction.has(mapping[0]):
				var target_address := int(instruction[mapping[0]])
				if not instruction_ids.has(target_address):
					return _failure("edge target $%04x was not decoded" % target_address)
				instruction[mapping[1]] = int(instruction_ids[target_address])
				instruction.erase(mapping[0])
		instructions.append(instruction)
	var entries := PackedInt32Array()
	for address in entry_addresses:
		entries.append(int(instruction_ids[address]))
	return {"ok": true, "entries": entries, "instructions": instructions}

static func _parse_instruction(rom: PackedByteArray, address: int, channel_kind: int,
		durations: PackedByteArray, context: Dictionary) -> Dictionary:
	if not _valid_range(address, 1):
		return _failure("instruction pointer $%04x is outside bank $0f" % address)
	var command := _read_byte(rom, address)
	if command < 0xd0:
		var duration_index := command >> 4
		return {"ok": true, "kind": "note", "duration_steps": int(durations[duration_index]),
			"pitch": command & 0x0f, "_next": address + 1}
	if command < 0xe0:
		if (command & 0x08) == 0:
			return {"ok": true, "kind": "set_octave", "semitone_base": (command & 0x07) * 12,
				"_next": address + 1}
		var direction := 1 if (command & 0x04) == 0 else -1
		return {"ok": true, "kind": "shift_octave",
			"semitones": direction * ((command & 0x03) + 1) * 12, "_next": address + 1}
	if command == 0xff:
		return {"ok": true, "kind": "end"}
	if command == 0xe0:
		if channel_kind == 3:
			return _immediate(rom, address, "set_wave_volume")
		return _resource_instruction(rom, address, "set_volume_envelope", "volume", context)
	if command == 0xe1:
		return _branch(rom, address, "jump", false)
	if command == 0xe2:
		return _branch(rom, address, "repeat_1", true)
	if command == 0xe3:
		return _immediate(rom, address, "set_counter_1")
	if command == 0xe4:
		return _resource_instruction(rom, address, "set_vibrato_envelope", "vibrato", context)
	if command == 0xe5 and channel_kind != 3:
		return _immediate(rom, address, "set_duty")
	if command == 0xe6:
		return _immediate(rom, address, "set_pan")
	if command == 0xe7 and channel_kind == 2:
		return _immediate(rom, address, "set_tempo")
	if command == 0xe8 and channel_kind == 3:
		return _resource_instruction(rom, address, "set_wave_pattern", "wave", context)
	if command == 0xe9:
		return _branch(rom, address, "repeat_2", true)
	if command == 0xea:
		return _immediate(rom, address, "set_counter_2")
	if command == 0xeb:
		if not _valid_range(address + 1, 3):
			return _failure("conditional at $%04x crosses the bank boundary" % address)
		var target := _read_word(rom, address + 2)
		if not _valid_range(target, 1):
			return _failure("conditional at $%04x targets $%04x outside bank $0f" % [address, target])
		return {"ok": true, "kind": "if_counter_1_equals",
			"value": _read_byte(rom, address + 1), "_target": target, "_next": address + 4}
	if command == 0xec and channel_kind == 2:
		return _immediate(rom, address, "set_double_time")
	if (command == 0xe5 and channel_kind == 3) or \
			(command == 0xe7 and channel_kind != 2) or \
			(command == 0xe8 and channel_kind != 3):
		return {"ok": true, "kind": "halt"}
	return _failure("instruction $%02x at $%04x is invalid on channel %d" %
		[command, address, channel_kind])

static func _immediate(rom: PackedByteArray, address: int, kind: String) -> Dictionary:
	if not _valid_range(address + 1, 1):
		return _failure("%s at $%04x crosses the bank boundary" % [kind, address])
	return {"ok": true, "kind": kind, "value": _read_byte(rom, address + 1),
		"_next": address + 2}

static func _branch(rom: PackedByteArray, address: int, kind: String,
		has_fallthrough: bool) -> Dictionary:
	if not _valid_range(address + 1, 2):
		return _failure("%s at $%04x crosses the bank boundary" % [kind, address])
	var target := _read_word(rom, address + 1)
	if not _valid_range(target, 1):
		return _failure("%s at $%04x targets $%04x outside bank $0f" % [kind, address, target])
	var result := {"ok": true, "kind": kind, "_target": target}
	if has_fallthrough:
		result["_next"] = address + 3
	return result

static func _resource_instruction(rom: PackedByteArray, address: int, kind: String,
		resource_kind: String, context: Dictionary) -> Dictionary:
	if not _valid_range(address + 1, 2):
		return _failure("%s at $%04x crosses the bank boundary" % [kind, address])
	var resolved := _resource_id(rom, _read_word(rom, address + 1), resource_kind, context)
	if not resolved.ok:
		return resolved
	return {"ok": true, "kind": kind, "resource_id": int(resolved.resource_id),
		"_next": address + 3}

static func _resource_id(rom: PackedByteArray, address: int, kind: String,
		context: Dictionary) -> Dictionary:
	var list_key := "%s_envelopes" % kind if kind != "wave" else "wave_patterns"
	var ids_key := "%s_envelope_ids" % kind if kind != "wave" else "wave_pattern_ids"
	var ids: Dictionary = context[ids_key]
	if ids.has(address):
		return {"ok": true, "resource_id": int(ids[address])}
	var decoded := _decode_wave(rom, address) if kind == "wave" else \
		_decode_envelope(rom, address, kind == "volume")
	if not decoded.ok:
		return decoded
	var resources: Array = context[list_key]
	var resource_id := resources.size()
	ids[address] = resource_id
	resources.append(decoded.resource)
	return {"ok": true, "resource_id": resource_id}

static func _decode_envelope(rom: PackedByteArray, start_address: int,
		terminal_ff: bool) -> Dictionary:
	var events: Array[Dictionary] = []
	var visited: Dictionary = {}
	var address := start_address
	while events.size() < MAX_ENVELOPE_EVENTS:
		if visited.has(address):
			var loop_index := int(visited[address])
			if loop_index >= events.size():
				return _failure("envelope at $%04x loops without an event" % start_address)
			return {"ok": true, "resource": {"events": events,
				"loop_event_index": loop_index, "terminal": false}}
		visited[address] = events.size()
		if not _valid_range(address, 1):
			return _failure("envelope at $%04x leaves bank $0f" % start_address)
		var duration := _read_byte(rom, address)
		if duration == 0:
			if not _valid_range(address + 1, 2):
				return _failure("envelope jump at $%04x crosses the bank boundary" % address)
			address = _read_word(rom, address + 1)
			continue
		if not _valid_range(address + 1, 1):
			return _failure("envelope event at $%04x crosses the bank boundary" % address)
		events.append({"duration": duration, "value": _read_byte(rom, address + 1)})
		address += 2
		if terminal_ff and duration == 0xff:
			return {"ok": true, "resource": {"events": events,
				"loop_event_index": -1, "terminal": true}}
	return _failure("envelope at $%04x exceeds %d events" % [start_address, MAX_ENVELOPE_EVENTS])

static func _decode_wave(rom: PackedByteArray, address: int) -> Dictionary:
	if not _valid_range(address, 16):
		return _failure("wave pattern at $%04x crosses the bank boundary" % address)
	var pattern := PackedByteArray()
	for index in 16:
		pattern.append(_read_byte(rom, address + index))
	return {"ok": true, "resource": pattern}

static func _validate_resources(decoded: Dictionary) -> String:
	for resource_spec in [
		["volume_envelopes", "volume envelope", 2],
		["vibrato_envelopes", "vibrato envelope", 2],
		["wave_patterns", "wave pattern", 16],
	]:
		var resources: Variant = decoded.get(resource_spec[0], [])
		if not resources is Array or resources.is_empty():
			return "music %s set is empty" % resource_spec[1]
		for resource in resources:
			if int(resource_spec[2]) == 16:
				if not resource is PackedByteArray or resource.size() != 16:
					return "music wave pattern is not 16 bytes"
			else:
				var envelope_error := _validate_envelope(resource, String(resource_spec[1]))
				if not envelope_error.is_empty():
					return envelope_error
	return ""

static func _validate_track(track: Variant, name: String, decoded: Dictionary) -> String:
	if not track is Dictionary:
		return "music %s graph is missing" % name
	var entries: Variant = track.get("entries", PackedInt32Array())
	var instructions: Variant = track.get("instructions", [])
	if not entries is PackedInt32Array or entries.size() != REQUEST_COUNT:
		return "music %s entry set is not %d requests" % [name, REQUEST_COUNT]
	if not instructions is Array or instructions.is_empty():
		return "music %s instruction graph is empty" % name
	for entry in entries:
		if entry < 0 or entry >= instructions.size():
			return "music %s has an invalid request entry" % name
	var valid_kinds := ["note", "set_octave", "shift_octave", "end", "halt",
		"set_wave_volume", "set_volume_envelope", "jump", "repeat_1", "set_counter_1",
		"set_vibrato_envelope", "set_duty", "set_pan", "set_tempo", "set_wave_pattern",
		"repeat_2", "set_counter_2", "if_counter_1_equals", "set_double_time"]
	for instruction in instructions:
		if not instruction is Dictionary or not valid_kinds.has(instruction.get("kind", "")):
			return "music %s has a malformed instruction" % name
		var kind := String(instruction.kind)
		for edge_key in ["next", "target"]:
			if instruction.has(edge_key) and (int(instruction[edge_key]) < 0 or
					int(instruction[edge_key]) >= instructions.size()):
				return "music %s has an invalid %s edge" % [name, edge_key]
		if kind == "jump" and not instruction.has("target"):
			return "music %s jump has no target" % name
		if ["repeat_1", "repeat_2", "if_counter_1_equals"].has(kind) and \
				(not instruction.has("next") or not instruction.has("target")):
			return "music %s conditional edge is incomplete" % name
		if not ["end", "halt", "jump", "repeat_1", "repeat_2",
				"if_counter_1_equals"].has(kind) and not instruction.has("next"):
			return "music %s operation %s has no successor" % [name, kind]
		if kind == "note" and (int(instruction.get("duration_steps", 0)) <= 0 or
				int(instruction.get("pitch", -1)) < 0 or int(instruction.get("pitch", -1)) > 0x0f):
			return "music %s has a malformed note" % name
		if kind == "set_pan" and (int(instruction.get("value", -1)) < 0 or
				int(instruction.get("value", -1)) > 3):
			return "music %s has an invalid stereo-pan selection" % name
		if kind.ends_with("envelope"):
			var resource_name := "volume_envelopes" if kind == "set_volume_envelope" else \
				"vibrato_envelopes"
			if int(instruction.get("resource_id", -1)) < 0 or \
					int(instruction.resource_id) >= decoded[resource_name].size():
				return "music %s has an invalid envelope resource" % name
		if kind == "set_wave_pattern" and (int(instruction.get("resource_id", -1)) < 0 or
				int(instruction.resource_id) >= decoded.wave_patterns.size()):
			return "music %s has an invalid wave resource" % name
	return ""

static func _validate_envelope(envelope: Variant, label: String) -> String:
	if not envelope is Dictionary or not envelope.get("events", null) is Array or \
			envelope.events.is_empty():
		return "music %s is empty" % label
	for event in envelope.events:
		if not event is Dictionary or int(event.get("duration", 0)) <= 0 or \
				int(event.get("duration", 0)) > 0xff or int(event.get("value", -1)) < 0 or \
				int(event.get("value", -1)) > 0xff:
			return "music %s has a malformed event" % label
	var loop_index := int(envelope.get("loop_event_index", -2))
	if loop_index < -1 or loop_index >= envelope.events.size():
		return "music %s has an invalid loop index" % label
	if bool(envelope.get("terminal", false)) == (loop_index >= 0):
		return "music %s must be terminal or looping" % label
	return ""

static func _read_byte(rom: PackedByteArray, address: int) -> int:
	return int(rom[_rom_offset(address)])

static func _read_word(rom: PackedByteArray, address: int) -> int:
	return _read_byte(rom, address) | (_read_byte(rom, address + 1) << 8)

static func _rom_offset(address: int) -> int:
	return ROM_BANK * 0x4000 + address - BANK_ADDRESS_BEGIN

static func _valid_range(address: int, size: int) -> bool:
	return size >= 0 and address >= BANK_ADDRESS_BEGIN and address + size <= BANK_ADDRESS_END

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

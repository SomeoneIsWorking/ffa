class_name FfaApuSfxDecoder
extends RefCounted

## Decodes FFA's bank-$0f sound-effect bytecode into bounded, address-free register events.
##
## Requests are one-based because soundEffectPlay decrements hSFX before indexing the 37-entry
## pointer tables. The private asset bundle retains only semantic duration/register events; it
## never retains the source bank or guest pointers.

const ROM_BANK := 0x0f
const BANK_ADDRESS_BEGIN := 0x4000
const BANK_ADDRESS_END := 0x8000
const CHANNEL_1_TABLE_ADDRESS := 0x7b3c
const CHANNEL_4_TABLE_ADDRESS := 0x7b86
const REQUEST_COUNT := 37
const MAX_EXECUTED_COMMANDS := 4096

static func decode(rom: PackedByteArray) -> Dictionary:
	var minimum_size := _rom_offset(BANK_ADDRESS_END - 1) + 1
	if rom.size() < minimum_size:
		return _failure("sound-effect decoder needs %d ROM bytes; got %d" %
			[minimum_size, rom.size()])
	var programs: Dictionary = {}
	for request_id in range(1, REQUEST_COUNT + 1):
		var table_index := request_id - 1
		var channel_1_pointer := _read_word(rom, CHANNEL_1_TABLE_ADDRESS + table_index * 2)
		var channel_4_pointer := _read_word(rom, CHANNEL_4_TABLE_ADDRESS + table_index * 2)
		var channel_1 := _decode_channel(rom, channel_1_pointer, 5, "channel 1")
		if not channel_1.ok:
			return _failure("SFX $%02x %s" % [request_id, channel_1.error])
		var channel_4 := _decode_channel(rom, channel_4_pointer, 2, "channel 4")
		if not channel_4.ok:
			return _failure("SFX $%02x %s" % [request_id, channel_4.error])
		programs[request_id] = {
			"request_id": request_id,
			"channel_1": channel_1,
			"channel_4": channel_4,
			"total_ticks": -1 if int(channel_1.loop_event_index) >= 0 or \
					int(channel_4.loop_event_index) >= 0 else \
					maxi(int(channel_1.total_ticks), int(channel_4.total_ticks)),
		}
	var decoded := {"ok": true, "request_count": REQUEST_COUNT, "programs": programs}
	var validation_error := validate(decoded)
	if not validation_error.is_empty():
		return _failure(validation_error)
	return decoded

static func validate(decoded: Dictionary) -> String:
	if not decoded.get("ok", false) or int(decoded.get("request_count", -1)) != REQUEST_COUNT:
		return "sound-effect request denominator is not %d" % REQUEST_COUNT
	var programs: Variant = decoded.get("programs", {})
	if not programs is Dictionary or programs.size() != REQUEST_COUNT:
		return "sound-effect program set is not %d entries" % REQUEST_COUNT
	for request_id in range(1, REQUEST_COUNT + 1):
		var program: Variant = programs.get(request_id, {})
		if not program is Dictionary or int(program.get("request_id", -1)) != request_id:
			return "sound-effect request $%02x is missing" % request_id
		var greatest_end := 0
		var has_loop := false
		for channel_entry in [["channel_1", 5], ["channel_4", 2]]:
			var channel: Variant = program.get(channel_entry[0], {})
			if not channel is Dictionary:
				return "sound-effect request $%02x %s program is missing" % [request_id, channel_entry[0]]
			var events: Variant = channel.get("events", [])
			if not events is Array:
				return "sound-effect request $%02x %s events are missing" % [request_id, channel_entry[0]]
			var previous_end := 0
			for event in events:
				if not event is Dictionary:
					return "sound-effect request $%02x has a malformed event" % request_id
				var start_tick := int(event.get("start_tick", -1))
				var duration_ticks := int(event.get("duration_ticks", 0))
				var registers: Variant = event.get("registers", PackedByteArray())
				if start_tick != previous_end or duration_ticks <= 0 or duration_ticks >= 0xf0 or \
						not registers is PackedByteArray or registers.size() != channel_entry[1]:
					return "sound-effect request $%02x has a non-contiguous or malformed %s event" % \
						[request_id, channel_entry[0]]
				previous_end = start_tick + duration_ticks
			var loop_event_index := int(channel.get("loop_event_index", -1))
			var loop_start_tick := int(channel.get("loop_start_tick", -1))
			var loop_period_ticks := int(channel.get("loop_period_ticks", 0))
			if loop_event_index < -1 or loop_event_index >= events.size():
				return "sound-effect request $%02x has an invalid %s loop index" % \
					[request_id, channel_entry[0]]
			if loop_event_index >= 0:
				has_loop = true
				if loop_start_tick != int(events[loop_event_index].start_tick) or loop_period_ticks <= 0 or \
						loop_start_tick + loop_period_ticks != previous_end:
					return "sound-effect request $%02x has an invalid %s loop span" % \
						[request_id, channel_entry[0]]
			elif loop_start_tick != -1 or loop_period_ticks != 0:
				return "sound-effect request $%02x has stray %s loop metadata" % \
					[request_id, channel_entry[0]]
			if int(channel.get("total_ticks", -1)) != previous_end:
				return "sound-effect request $%02x %s duration is inconsistent" % \
					[request_id, channel_entry[0]]
			greatest_end = maxi(greatest_end, previous_end)
		var expected_total := -1 if has_loop else greatest_end
		if int(program.get("total_ticks", -2)) != expected_total:
			return "sound-effect request $%02x total duration is inconsistent" % request_id
	return ""

static func _decode_channel(rom: PackedByteArray, start_address: int, register_count: int,
		channel_name: String) -> Dictionary:
	if not _valid_address(start_address):
		return _failure("%s pointer $%04x is outside bank $0f" % [channel_name, start_address])
	var events: Array[Dictionary] = []
	var cursor := start_address
	var loop_counter := 0
	var total_ticks := 0
	var commands := 0
	var visited: Dictionary = {}
	while commands < MAX_EXECUTED_COMMANDS:
		var state_key := "%04x:%02x" % [cursor, loop_counter]
		if visited.has(state_key):
			var loop_state: Dictionary = visited[state_key]
			var loop_event_index := int(loop_state.event_index)
			var loop_start_tick := int(loop_state.total_ticks)
			if loop_event_index >= events.size() or total_ticks <= loop_start_tick:
				return _failure("%s repeats control flow without producing audio" % channel_name)
			return {"ok": true, "events": events, "total_ticks": total_ticks,
				"loop_event_index": loop_event_index, "loop_start_tick": loop_start_tick,
				"loop_period_ticks": total_ticks - loop_start_tick,
				"executed_commands": commands}
		visited[state_key] = {"event_index": events.size(), "total_ticks": total_ticks}
		commands += 1
		if not _valid_address(cursor):
			return _failure("%s command pointer $%04x left bank $0f" % [channel_name, cursor])
		var command := _read_byte(rom, cursor)
		cursor += 1
		if command == 0:
			return {"ok": true, "events": events, "total_ticks": total_ticks,
				"loop_event_index": -1, "loop_start_tick": -1, "loop_period_ticks": 0,
				"executed_commands": commands}
		if command == 0xef:
			if not _valid_range(cursor, 2):
				return _failure("%s loop target operand crosses the bank boundary" % channel_name)
			var target := _read_word(rom, cursor)
			cursor += 2
			loop_counter = (loop_counter - 1) & 0xff
			if loop_counter != 0:
				if not _valid_address(target):
					return _failure("%s loop target $%04x is outside bank $0f" % [channel_name, target])
				cursor = target
			continue
		if command >= 0xf0:
			loop_counter = command & 0x0f
			continue
		if not _valid_range(cursor, register_count):
			return _failure("%s register event crosses the bank boundary" % channel_name)
		var registers := PackedByteArray()
		for register_index in register_count:
			registers.append(_read_byte(rom, cursor + register_index))
		cursor += register_count
		events.append({"start_tick": total_ticks, "duration_ticks": command,
			"registers": registers})
		total_ticks += command
	return _failure("%s executed %d commands without a terminator" %
		[channel_name, MAX_EXECUTED_COMMANDS])

static func _read_byte(rom: PackedByteArray, address: int) -> int:
	return int(rom[_rom_offset(address)])

static func _read_word(rom: PackedByteArray, address: int) -> int:
	return _read_byte(rom, address) | (_read_byte(rom, address + 1) << 8)

static func _rom_offset(address: int) -> int:
	return ROM_BANK * 0x4000 + address - BANK_ADDRESS_BEGIN

static func _valid_address(address: int) -> bool:
	return address >= BANK_ADDRESS_BEGIN and address < BANK_ADDRESS_END

static func _valid_range(address: int, size: int) -> bool:
	return size >= 0 and address >= BANK_ADDRESS_BEGIN and address + size <= BANK_ADDRESS_END

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

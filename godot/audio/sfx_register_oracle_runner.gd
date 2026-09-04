extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_sfx_decoder.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const SCHEMA := "ffa.sfx-register-program/v1"

func _init() -> void:
	var output_path := _argument_value("--out")
	if output_path.is_empty():
		_finish_with_error("--out is required")
		return
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_finish_with_error("could not load the FFA ROM: %s" % loaded.error)
		return
	var decoded := Decoder.decode(loaded.bytes)
	loaded.erase("bytes")
	if not decoded.ok:
		_finish_with_error("could not decode FFA SFX programs: %s" % decoded.error)
		return
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		_finish_with_error("could not open %s: %s" %
			[output_path, error_string(FileAccess.get_open_error())])
		return
	file.store_line(JSON.stringify({
		"record": "metadata",
		"schema": SCHEMA,
		"producer": "godot-native-sfx-decoder",
		"rom_sha1": RomSource.BASE_ROM_SHA1,
		"declared_cases": Decoder.REQUEST_COUNT,
	}))
	for request_id in range(1, Decoder.REQUEST_COUNT + 1):
		var program: Dictionary = decoded.programs[request_id]
		file.store_line(JSON.stringify({
			"record": "case",
			"request_id": request_id,
			"total_ticks": int(program.total_ticks),
			"channel_1": _channel_record(program.channel_1),
			"channel_4": _channel_record(program.channel_4),
		}))
	file.close()
	print("FFA native SFX register oracle: %d/%d requests written to %s" %
		[Decoder.REQUEST_COUNT, Decoder.REQUEST_COUNT, output_path])
	quit(0)

func _channel_record(channel: Dictionary) -> Dictionary:
	var events: Array[Dictionary] = []
	for event in channel.events:
		events.append({
			"start_tick": int(event.start_tick),
			"duration_ticks": int(event.duration_ticks),
			"registers": Array(event.registers),
		})
	return {
		"events": events,
		"total_ticks": int(channel.total_ticks),
		"loop_event_index": int(channel.loop_event_index),
		"loop_start_tick": int(channel.loop_start_tick),
		"loop_period_ticks": int(channel.loop_period_ticks),
	}

func _argument_value(name: String) -> String:
	var arguments := OS.get_cmdline_user_args()
	for index in arguments.size():
		if arguments[index] == name and index + 1 < arguments.size():
			return arguments[index + 1]
	return ""

func _finish_with_error(message: String) -> void:
	push_error("FFA native SFX register oracle: " + message)
	quit(1)

extends SceneTree

const Decoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const Sequencer = preload("res://godot/audio/ffa_apu_music_sequencer.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const SCHEMA := "ffa.music-register-lifecycle/v2"
const CYCLE_SEARCH_FRAME_LIMIT := 30000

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
		_finish_with_error("could not decode FFA music: %s" % decoded.error)
		return
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		_finish_with_error("could not open %s: %s" %
			[output_path, error_string(FileAccess.get_open_error())])
		return
	file.store_line(JSON.stringify({
		"record": "metadata",
		"schema": SCHEMA,
		"producer": "godot-native-music-sequencer",
		"rom_sha1": RomSource.BASE_ROM_SHA1,
		"declared_cases": Decoder.REQUEST_COUNT,
		"max_frames_per_case": CYCLE_SEARCH_FRAME_LIMIT,
	}))
	var total_frames := 0
	var lifecycle_counts := {"finished": 0, "halted": 0, "looped": 0, "active": 0}
	for request_id in range(1, Decoder.REQUEST_COUNT + 1):
		var sequencer := Sequencer.new()
		var error := sequencer.configure(decoded)
		if error.is_empty():
			error = sequencer.start(request_id)
		if not error.is_empty():
			file.close()
			_finish_with_error("music $%02x setup failed: %s" % [request_id, error])
			return
		var seen_states := {sequencer.cycle_key(): 0}
		var terminal_state := ""
		for frame in CYCLE_SEARCH_FRAME_LIMIT:
			var result: Dictionary = sequencer.tick_frame()
			if not result.ok:
				file.close()
				_finish_with_error("music $%02x frame %d failed: %s" %
					[request_id, frame, result.error])
				return
			file.store_line(JSON.stringify({
				"record": "frame",
				"request_id": request_id,
				"frame": frame,
				"writes": result.writes,
			}))
			total_frames += 1
			if result.halted:
				terminal_state = "halted"
				_store_lifecycle(file, request_id, terminal_state, frame + 1)
				break
			if result.finished:
				terminal_state = "finished"
				_store_lifecycle(file, request_id, terminal_state, frame + 1)
				break
			var state_key := sequencer.cycle_key()
			if seen_states.has(state_key):
				terminal_state = "looped"
				var loop_start := int(seen_states[state_key])
				_store_lifecycle(file, request_id, terminal_state, frame + 1, loop_start)
				break
			seen_states[state_key] = frame + 1
		if terminal_state.is_empty():
			terminal_state = "active"
			_store_lifecycle(file, request_id, terminal_state, CYCLE_SEARCH_FRAME_LIMIT)
		lifecycle_counts[terminal_state] += 1
	file.close()
	print(("FFA native music register oracle: %d/%d lifecycle-complete requests, %d frames " +
		"(%d finished, %d halted, %d looped, %d active) written to %s") %
		[Decoder.REQUEST_COUNT, Decoder.REQUEST_COUNT, total_frames,
		lifecycle_counts.finished, lifecycle_counts.halted, lifecycle_counts.looped,
		lifecycle_counts.active, output_path])
	quit(0)

func _store_lifecycle(file: FileAccess, request_id: int, state: String, frame_count: int,
		loop_start := -1) -> void:
	var record := {
		"record": "lifecycle",
		"request_id": request_id,
		"state": state,
		"frame_count": frame_count,
	}
	if loop_start >= 0:
		record.loop_start = loop_start
		record.loop_period = frame_count - loop_start
	file.store_line(JSON.stringify(record))

func _argument_value(name: String) -> String:
	var arguments := OS.get_cmdline_user_args()
	for index in arguments.size():
		if arguments[index] == name and index + 1 < arguments.size():
			return arguments[index + 1]
	return ""

func _finish_with_error(message: String) -> void:
	push_error("FFA native music register oracle: " + message)
	quit(1)
